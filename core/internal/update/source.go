package update

import (
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strings"
)

// Source identifies an archive and its signed checksum list.
type Source struct {
	File         string `json:"file"`
	URL          string `json:"url"`
	ChecksumsURL string `json:"checksums_url"`
	SignatureURL string `json:"signature_url"`
}

const packageFile = "package.json"
const versionPrefix = "# Arman VPN version: "
const amirVersionPrefix = "# AMiR VPN version: "

// GitHub uses its numeric repository ID as the first object-path component.
// Pin that ID as well as the storage host so another repository's object
// cannot serve as this updater's download destination.
const releaseAssetRepositoryID = "1470071874"

var releaseAssetObject = regexp.MustCompile(`^[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$`)

func (m *Manager) defaultSource(v string) Source {
	base := m.baseURL + "v" + v + "/"
	name := AssetName(v)
	if m.baseURL == releasesURL && thePackage.releaseName != "" {
		name = thePackage.releaseName
	}
	return Source{name, base + name, base + SumsFile, base + SigFile}
}

func (s Source) validate() error {
	if err := validPackageName(s.File); err != nil {
		return err
	}
	for _, raw := range []string{s.URL, s.ChecksumsURL, s.SignatureURL} {
		u, err := url.Parse(raw)
		if err != nil || u.Hostname() == "" || u.User != nil || u.Fragment != "" {
			return fmt.Errorf("invalid update URL")
		}
		if u.Scheme != "https" && !(u.Scheme == "http" && isLoopback(u.Hostname())) {
			return fmt.Errorf("update URLs must use HTTPS")
		}
	}
	return nil
}

func isLoopback(host string) bool {
	ip := net.ParseIP(host)
	return host == "localhost" || (ip != nil && ip.IsLoopback())
}

// validateSource limits production downloads to the versioned assets in the
// AMiR VPN repository. Local update tests can supply paths on their own origin.
func (m *Manager) validateSource(v string, source Source) error {
	if err := source.validate(); err != nil {
		return err
	}
	if m.baseURL == releasesURL {
		if source != m.defaultSource(v) {
			return fmt.Errorf("updates must use assets from Amir3M/POL for version %s", v)
		}
		return nil
	}
	server, _ := url.Parse(m.baseURL)
	for _, raw := range []string{source.URL, source.ChecksumsURL, source.SignatureURL} {
		u, _ := url.Parse(raw)
		if u.Scheme != server.Scheme || u.Host != server.Host {
			return fmt.Errorf("test update URLs must use the configured local server")
		}
	}
	return nil
}

// checkRedirect allows GitHub's single release-storage hop, confined to
// this repository. A locally configured test server stays on its origin.
func (m *Manager) checkRedirect(req *http.Request, via []*http.Request) error {
	if len(via) != 1 || req.URL.User != nil || req.URL.Fragment != "" ||
		req.URL.Opaque != "" {
		return http.ErrUseLastResponse
	}
	from, to := via[0].URL, req.URL
	if m.baseURL != releasesURL {
		if isLoopback(from.Hostname()) && to.Host == from.Host && to.Scheme == from.Scheme {
			return nil
		}
		return http.ErrUseLastResponse
	}
	if from.Scheme != "https" || from.Host != "github.com" ||
		!strings.HasPrefix(from.Path, releaseRepositoryPath) ||
		to.Scheme != "https" || to.EscapedPath() != to.Path {
		return http.ErrUseLastResponse
	}
	storagePath := "/github-production-release-asset/"
	switch to.Host {
	case "release-assets.githubusercontent.com":
	case "objects.githubusercontent.com":
		storagePath = "/github-production-release-asset-2e65be/"
	default:
		return http.ErrUseLastResponse
	}
	object, ok := strings.CutPrefix(to.Path, storagePath+releaseAssetRepositoryID+"/")
	if !ok || !releaseAssetObject.MatchString(object) {
		return http.ErrUseLastResponse
	}
	req.Header.Del("Referer")
	return nil
}

func validPackageName(name string) error {
	// Names are portable across the supported systems, including Windows.
	if name == "" || strings.ContainsAny(name, "/\\:\x00\r\n") || strings.Contains(name, "..") || strings.TrimSpace(name) != name {
		return fmt.Errorf("invalid update file name")
	}
	ending := ".tar.gz"
	if strings.HasSuffix(AssetName("1.0.0"), ".zip") {
		ending = ".zip"
	}
	if !strings.HasSuffix(name, ending) {
		return fmt.Errorf("the update package must be a %s archive", ending)
	}
	return nil
}

// checkedPackageHash binds a fixed filename to the requested version.
// New releases sign a version comment together with their checksums;
// earlier releases bind it through the signed versioned filename.
func checkedPackageHash(sums, sig []byte, name, v string) (string, error) {
	want, err := checkedHash(sums, sig, name)
	if err != nil {
		return "", err
	}
	var signedVersion string
	for _, line := range strings.Split(string(sums), "\n") {
		for _, prefix := range []string{amirVersionPrefix, versionPrefix} {
			value, ok := strings.CutPrefix(strings.TrimSpace(line), strings.TrimSpace(prefix))
			if !ok {
				continue
			}
			if signedVersion != "" {
				return "", bad("the release's checksum list repeats its version")
			}
			signedVersion = strings.TrimSpace(value)
			if !isVersion(signedVersion) {
				return "", bad("the release's checksum list has an invalid version")
			}
		}
	}
	if signedVersion != "" {
		if signedVersion != v {
			return "", bad("the signed release version does not match %s", v)
		}
	} else if ParseSums(sums)[AssetName(v)] != want {
		return "", bad("the signed checksum list does not bind the package to version %s", v)
	}
	return want, nil
}

func (m *Manager) cachedPackageName(v string) (string, error) {
	data, err := os.ReadFile(filepath.Join(m.versionDir(v), packageFile))
	if err != nil {
		return "", err
	}
	var saved Source
	if err := json.Unmarshal(data, &saved); err != nil {
		return "", err
	}
	// Earlier versions stored only the file name. Without the source
	// details, an existing download must be replaced before installation.
	if err := m.validateSource(v, saved); err != nil {
		return "", err
	}
	return saved.File, nil
}
