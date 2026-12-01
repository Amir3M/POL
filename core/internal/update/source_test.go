package update

import (
	"crypto/ed25519"
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func signVersion(r *release, v string) {
	r.sign()
	appendSignedVersion(r, versionPrefix+v)
}

func appendSignedVersion(r *release, label string) {
	r.files[SumsFile] = append(r.files[SumsFile], []byte(label+"\n")...)
	r.files[SigFile] = []byte(base64.StdEncoding.EncodeToString(ed25519.Sign(r.priv, r.files[SumsFile])))
}

func TestManifestDownloadUsesExactURLsAndSurvivesRestart(t *testing.T) {
	r := newRelease(t, "1.2.3")
	name := "Arman-VPN-Windows-x64.zip"
	r.files[name] = r.files[AssetName(r.version)]
	delete(r.files, AssetName(r.version))
	signVersion(r, r.version)
	var paths []string
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		paths = append(paths, req.URL.RequestURI())
		file := map[string]string{"/metadata/checksums": SumsFile, "/metadata/signature": SigFile, "/fetch": name}[req.URL.Path]
		if file == "" {
			http.NotFound(w, req)
			return
		}
		w.Write(r.files[file])
	}))
	defer server.Close()
	source := Source{name, server.URL + "/fetch?arch=x64", server.URL + "/metadata/checksums", server.URL + "/metadata/signature"}
	appDir, dataDir := appFolder(t, "1.0.0", true)
	opts := Options{DataDir: dataDir, AppDir: appDir, Current: "1.0.0"}
	t.Setenv(ServerEnv, server.URL)
	m := New(opts)
	if err := m.DownloadFrom(r.version, source); err != nil {
		t.Fatal(err)
	}
	if s := waitState(t, m); s.State != StateReady {
		t.Fatalf("download: %+v", s)
	}
	if strings.Join(paths, "|") != "/metadata/checksums|/metadata/signature|/fetch?arch=x64" {
		t.Fatalf("requested %v", paths)
	}
	restarted := New(opts)
	if s := restarted.Status(); s.State != StateReady || s.Version != r.version {
		t.Fatalf("restart: %+v", s)
	}
	pkg, err := restarted.checkPackage(r.version)
	if err != nil || filepath.Base(pkg) != name {
		t.Fatalf("package: %q %v", pkg, err)
	}
	unpacked := t.TempDir()
	if err := thePackage.unpack(pkg, unpacked); err != nil {
		t.Fatal(err)
	}
	if read(t, filepath.Join(unpacked, thePackage.app)) != "app 1.2.3" {
		t.Fatal("wrong package unpacked")
	}
	// The normal install path must reuse this cached fixed-name archive,
	// preserving the installed copy's settings and uninstaller.
	installed(t, appDir, dataDir, "--hidden")
	var processes fakeProcesses
	processes.install(t)
	if err := Apply(dataDir); err != nil {
		t.Fatal(err)
	}
	if read(t, filepath.Join(appDir, thePackage.app)) != "app 1.2.3" ||
		read(t, filepath.Join(dataDir, "config.json")) != "the user's settings" ||
		read(t, filepath.Join(appDir, "unins000.exe")) != "uninstaller" {
		t.Fatal("the fixed-name update did not preserve the installation")
	}
	write(t, pkg, "tampered")
	if _, err := restarted.checkPackage(r.version); err == nil {
		t.Fatal("changed package accepted before installation")
	}
}

func TestFixedPackageNeedsASignedMatchingVersion(t *testing.T) {
	for _, mode := range []string{"matching", "older", "missing", "tampered", "legacy alias"} {
		t.Run(mode, func(t *testing.T) {
			r := newRelease(t, "1.2.3")
			name := "Arman-VPN-Windows-x64.zip"
			r.files[name] = r.files[AssetName(r.version)]
			if mode != "legacy alias" {
				delete(r.files, AssetName(r.version))
			}
			switch mode {
			case "older":
				signVersion(r, "1.1.0")
			case "missing", "legacy alias":
				r.sign()
			default:
				signVersion(r, r.version)
			}
			if mode == "tampered" {
				r.files[SumsFile] = append(r.files[SumsFile], []byte("unsigned change")...)
			}
			srv := r.serve(t)
			base := srv.URL + "/releases/download/v" + r.version + "/"
			appDir, dataDir := appFolder(t, "1.0.0", false)
			m := newManager(appDir, dataDir)
			if err := m.DownloadFrom(r.version, Source{name, base + name, base + SumsFile, base + SigFile}); err != nil {
				t.Fatal(err)
			}
			s := waitState(t, m)
			valid := mode == "matching" || mode == "legacy alias"
			if (s.State == StateReady) != valid {
				t.Fatalf("%s: %+v", mode, s)
			}
			if !valid {
				if _, err := os.Stat(m.versionDir(r.version)); !os.IsNotExist(err) {
					t.Fatalf("failed download retained: %v", err)
				}
			}
		})
	}
}

func TestManifestSourceRejectsUnsafeURLsAndPaths(t *testing.T) {
	base := Source{"package.zip", "https://downloads.example/app", "https://cdn.example/sums", "https://cdn.example/sig"}
	if err := base.validate(); err != nil {
		t.Fatal(err)
	}
	for _, raw := range []string{"http://example.com/app", "file:///tmp/app", "https://user:pass@example.com/app", "https://example.com/app#fragment", ""} {
		source := base
		source.URL = raw
		if source.validate() == nil {
			t.Errorf("accepted URL %q", raw)
		}
	}
	for _, name := range []string{"../package.zip", `..\package.zip`, "C:package.zip", "package.exe", "", "package.zip\n"} {
		source := base
		source.File = name
		if source.validate() == nil {
			t.Errorf("accepted file %q", name)
		}
	}
}

func TestProductionUpdatesUseOwnVersionedRelease(t *testing.T) {
	t.Setenv(ServerEnv, "https://unrelated.example")
	m := New(Options{DataDir: t.TempDir(), Current: "1.0.0"})
	v := "1.1.0"
	want := "https://github.com/Amir3M/POL/releases/download/v1.1.0/"
	source := m.defaultSource(v)
	if source.URL != want+source.File || source.ChecksumsURL != want+SumsFile ||
		source.SignatureURL != want+SigFile {
		t.Fatalf("wrong download origin: %+v", source)
	}
	if source.File != "amir-vpn-windows-x64.zip" {
		t.Fatalf("wrong Windows asset: %s", source.File)
	}
	if err := m.validateSource(v, source); err != nil {
		t.Fatal(err)
	}
	source.URL = "https://github.com/armanlife/arman-vpn-client/releases/download/v1.1.0/" + source.File
	if err := m.DownloadFrom(v, source); err == nil {
		t.Fatal("accepted upstream release")
	}
	source = m.defaultSource(v)
	source.SignatureURL = strings.Replace(source.SignatureURL, "/v1.1.0/", "/v1.0.1/", 1)
	if err := m.DownloadFrom(v, source); err == nil {
		t.Fatal("accepted signature from the wrong release")
	}
}

func TestAMiRVersionMarker(t *testing.T) {
	r := newRelease(t, "1.2.3")
	name := "amir-vpn-windows-x64.zip"
	r.files[name] = r.files[AssetName(r.version)]
	delete(r.files, AssetName(r.version))
	r.sign()
	appendSignedVersion(r, amirVersionPrefix+r.version)
	if _, err := checkedPackageHash(r.files[SumsFile], r.files[SigFile], name, r.version); err != nil {
		t.Fatalf("signed AMiR release: %v", err)
	}
	if _, err := checkedPackageHash(r.files[SumsFile], r.files[SigFile], name, "1.2.4"); err == nil {
		t.Fatal("accepted a different version")
	}
	appendSignedVersion(r, versionPrefix+r.version)
	if _, err := checkedPackageHash(r.files[SumsFile], r.files[SigFile], name, r.version); err == nil {
		t.Fatal("accepted duplicate version markers")
	}
}

func TestReleaseRedirectStaysInThisRepository(t *testing.T) {
	m := &Manager{baseURL: releasesURL}
	url := m.defaultSource("1.2.3").URL
	start, err := http.NewRequest(http.MethodGet, url, nil)
	if err != nil {
		t.Fatal(err)
	}
	asset := "79eeebc9-5b41-4d03-aeee-55b7623d575d"
	modern := "https://release-assets.githubusercontent.com/github-production-release-asset/1470071874/"
	legacy := "https://objects.githubusercontent.com/github-production-release-asset-2e65be/1470071874/"
	for _, tc := range []struct {
		url string
		ok  bool
	}{
		{modern + asset + "?signature=example", true},
		{legacy + asset, true},
		{"http" + strings.TrimPrefix(modern, "https") + asset, false},
		{strings.Replace(modern, "1470071874", "1470071875", 1) + asset, false},
		{strings.Replace(modern, ".com/", ".com.example/", 1) + asset, false},
		{strings.Replace(modern, ".com/", ".com:443/", 1) + asset, false},
		{strings.Replace(modern, "https://", "https://user@", 1) + asset, false},
		{modern + "%2f" + asset, false},
		{modern + asset + "/other", false},
		{"https://example.test/" + asset, false},
		{"https://github.com/armanlife/arman-vpn-client/releases/download/v1.2.3/package.zip", false},
	} {
		req, err := http.NewRequest(http.MethodGet, tc.url, nil)
		if err != nil {
			t.Fatal(err)
		}
		if err := m.checkRedirect(req, []*http.Request{start}); (err == nil) != tc.ok {
			t.Errorf("redirect to %s: %v, want accepted=%v", tc.url, err, tc.ok)
		}
		if err := m.checkRedirect(req, []*http.Request{start, req}); !errors.Is(err, http.ErrUseLastResponse) {
			t.Errorf("accepted a second redirect to %s", tc.url)
		}
	}
}

func TestCachedReleaseRequiresOwnSource(t *testing.T) {
	t.Setenv(ServerEnv, "")
	r := newRelease(t, "1.2.3")
	appDir, dataDir := appFolder(t, "1.0.0", false)
	m := newManager(appDir, dataDir)
	source := m.defaultSource(r.version)
	r.files[source.File] = r.files[AssetName(r.version)]
	r.sign()
	appendSignedVersion(r, amirVersionPrefix+r.version)
	dir := m.versionDir(r.version)
	for _, name := range []string{source.File, SumsFile, SigFile} {
		write(t, filepath.Join(dir, name), string(r.files[name]))
	}
	saveSource := func(s Source) {
		data, err := json.Marshal(s)
		if err != nil {
			t.Fatal(err)
		}
		write(t, filepath.Join(dir, packageFile), string(data))
	}
	saveSource(Source{File: source.File})
	if _, err := m.checkPackage(r.version); err == nil {
		t.Fatal("accepted an old cache entry with no source")
	}
	foreign := source
	foreign.URL = strings.Replace(foreign.URL, "Amir3M/POL", "another/project", 1)
	saveSource(foreign)
	if _, err := m.checkPackage(r.version); err == nil {
		t.Fatal("accepted a cached archive from another repo")
	}
	saveSource(source)
	if _, err := m.checkPackage(r.version); err != nil {
		t.Fatalf("the verified archive was rejected: %v", err)
	}
}

func TestRedirectKeepsLoopbackFixtureOnSameOrigin(t *testing.T) {
	m := &Manager{baseURL: "http://127.0.0.1:8080/releases/download/"}
	from, err := http.NewRequest(http.MethodGet, m.defaultSource("1.2.3").URL, nil)
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		url string
		ok  bool
	}{
		{"http://127.0.0.1:8080/fixture/package", true},
		{"http://127.0.0.1:8081/fixture/package", false},
		{"https://127.0.0.1:8080/fixture/package", false},
		{"http://localhost:8080/fixture/package", false},
	} {
		to, err := http.NewRequest(http.MethodGet, tc.url, nil)
		if err != nil {
			t.Fatal(err)
		}
		if err := m.checkRedirect(to, []*http.Request{from}); (err == nil) != tc.ok {
			t.Errorf("fixture redirect to %s: %v, want accepted=%v", tc.url, err, tc.ok)
		}
	}
}
