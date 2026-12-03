// SPDX-License-Identifier: GPL-3.0-or-later
package main

import (
	"bufio"
	"bytes"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"io"
	"net"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"

	"golang.org/x/crypto/ssh"
)

const probeTarget = "example.com:443"

// Only the enrolled line can be written. Credentials and private keys never
// reach the remote command. Existing files, permissions and sshd settings stay intact.
const registerCommand = `set -eu
umask 077
case "$HOME" in /*) ;; *) exit 1 ;; esac
dir="$HOME/.ssh"
file="$dir/authorized_keys"
[ ! -L "$dir" ] && [ ! -L "$file" ] || exit 1
if [ ! -d "$dir" ]; then mkdir -m 700 -- "$dir"; fi
if [ -e "$file" ]; then [ -f "$file" ] && [ -w "$file" ] || exit 1; fi
IFS= read -r entry
case "$entry" in 'restrict,port-forwarding,command="/bin/false" ssh-ed25519 '*) ;; *) exit 1 ;; esac
if [ -f "$file" ] && grep -Fqx -- "$entry" "$file"; then exit 0; fi
printf '\n%s\n' "$entry" >> "$file"`

var validHost = regexp.MustCompile(`^[A-Za-z0-9](?:[A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$`)
var validUser = regexp.MustCompile(`^[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}$`)
var pinMismatch = errors.New("host_key")

type request struct {
	Mode     string
	Server   string
	Port     int
	User     string
	Trust    string
	Password string
	Identity string
	Approved bool
}

type result struct {
	Status  string `json:"status"`
	HostKey string `json:"hostKey,omitempty"`
}

func matcher(trust string) (func(ssh.PublicKey) bool, error) {
	if fingerprint, ok := strings.CutPrefix(trust, "SHA256:"); ok {
		decoded, err := base64.RawStdEncoding.DecodeString(fingerprint)
		if err != nil || len(decoded) != 32 {
			return nil, pinMismatch
		}
		return func(key ssh.PublicKey) bool {
			return subtle.ConstantTimeCompare([]byte(ssh.FingerprintSHA256(key)), []byte(trust)) == 1
		}, nil
	}
	key, _, options, rest, err := ssh.ParseAuthorizedKey([]byte(trust))
	if err != nil || key.Type() != ssh.KeyAlgoED25519 || len(options) != 0 || len(bytes.TrimSpace(rest)) != 0 {
		return nil, pinMismatch
	}
	return func(candidate ssh.PublicKey) bool {
		return subtle.ConstantTimeCompare(key.Marshal(), candidate.Marshal()) == 1
	}, nil
}

func connect(r request, match func(ssh.PublicKey) bool, auth ssh.AuthMethod) (*ssh.Client, string, string) {
	address := net.JoinHostPort(r.Server, strconv.Itoa(r.Port))
	conn, err := net.DialTimeout("tcp", address, 8*time.Second)
	if err != nil {
		return nil, "", "network"
	}
	if err = conn.SetDeadline(time.Now().Add(14 * time.Second)); err != nil {
		conn.Close()
		return nil, "", "network"
	}
	var observed string
	config := &ssh.ClientConfig{
		User:              r.User,
		Auth:              []ssh.AuthMethod{auth},
		HostKeyAlgorithms: []string{ssh.KeyAlgoED25519},
		HostKeyCallback: func(_ string, _ net.Addr, key ssh.PublicKey) error {
			if !match(key) {
				return pinMismatch
			}
			observed = strings.TrimSpace(string(ssh.MarshalAuthorizedKey(key)))
			return nil
		},
	}
	tunnel, channels, requests, err := ssh.NewClientConn(conn, address, config)
	if err != nil {
		conn.Close()
		if errors.Is(err, pinMismatch) || strings.Contains(err.Error(), "no common algorithms for host key") {
			return nil, "", "host_key"
		}
		if strings.Contains(err.Error(), "unable to authenticate") {
			return nil, "", "auth"
		}
		return nil, "", "network"
	}
	return ssh.NewClient(tunnel, channels, requests), observed, ""
}

func forward(client *ssh.Client) bool {
	probe, err := client.Dial("tcp", probeTarget)
	if err != nil {
		return false
	}
	probe.Close()
	return true
}

func keyFile(path string) (ssh.Signer, error) {
	file, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	data, err := io.ReadAll(io.LimitReader(file, 64*1024))
	if err != nil {
		return nil, err
	}
	defer clear(data)
	return ssh.ParsePrivateKey(data)
}

// The GUI creates the parent directory and restricts its Windows ACL before launch.
func generate(path string) (ssh.Signer, error) {
	_, key, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		return nil, err
	}
	defer clear(key)
	block, err := ssh.MarshalPrivateKey(key, "LVA-Personal-Proxy")
	if err != nil {
		return nil, err
	}
	defer clear(block.Bytes)
	signer, err := ssh.NewSignerFromKey(append(ed25519.PrivateKey(nil), key...))
	if err != nil {
		return nil, err
	}
	file, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if err != nil {
		return nil, err
	}
	err = pem.Encode(file, block)
	if closeErr := file.Close(); err == nil {
		err = closeErr
	}
	if err == nil {
		err = os.WriteFile(path+".pub", ssh.MarshalAuthorizedKey(signer.PublicKey()), 0600)
	}
	return signer, err
}

func execute(r request) result {
	if !filepath.IsAbs(r.Identity) {
		return result{Status: "input"}
	}
	if r.Mode == "generate" {
		if _, err := generate(r.Identity); err != nil {
			return result{Status: "identity"}
		}
		return result{Status: "ok"}
	}
	if !validHost.MatchString(r.Server) || !validUser.MatchString(r.User) || r.Port < 1 || r.Port > 65535 {
		return result{Status: "input"}
	}
	match, err := matcher(r.Trust)
	if err != nil {
		return result{Status: "host_key"}
	}

	var signer ssh.Signer
	switch r.Mode {
	case "enroll":
		if !r.Approved || r.Password == "" {
			return result{Status: "consent"}
		}
		passwordClient, _, failure := connect(r, match, ssh.Password(r.Password))
		if failure != "" {
			return result{Status: failure}
		}
		if !forward(passwordClient) {
			passwordClient.Close()
			return result{Status: "forwarding"}
		}
		defer passwordClient.Close()
		signer, err = generate(r.Identity)
		if err != nil {
			return result{Status: "identity"}
		}
		session, err := passwordClient.NewSession()
		if err != nil {
			return result{Status: "registration"}
		}
		session.Stdin = strings.NewReader(`restrict,port-forwarding,command="/bin/false" ` +
			strings.TrimSpace(string(ssh.MarshalAuthorizedKey(signer.PublicKey()))) + " LVA-Personal-Proxy\n")
		err = session.Run(registerCommand)
		session.Close()
		if err != nil {
			return result{Status: "registration"}
		}
	case "verify":
		signer, err = keyFile(r.Identity)
		if err != nil {
			return result{Status: "identity"}
		}
	default:
		return result{Status: "input"}
	}
	client, observed, failure := connect(r, match, ssh.PublicKeys(signer))
	if failure != "" {
		return result{Status: failure}
	}
	defer client.Close()
	if !forward(client) {
		return result{Status: "forwarding"}
	}
	return result{Status: "ok", HostKey: observed}
}

func main() {
	var r request
	reader := bufio.NewReader(io.LimitReader(os.Stdin, 64*1024))
	// Windows PowerShell or .NET Framework may prefix a redirected UTF-8 stream
	// with a preamble, depending on the console encoding.
	if prefix, _ := reader.Peek(3); bytes.Equal(prefix, []byte{0xef, 0xbb, 0xbf}) {
		reader.Discard(3)
	}
	decoder := json.NewDecoder(reader)
	decoder.DisallowUnknownFields()
	if decoder.Decode(&r) != nil {
		json.NewEncoder(os.Stdout).Encode(result{Status: "input"})
		return
	}
	json.NewEncoder(os.Stdout).Encode(execute(r))
}
