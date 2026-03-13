package main

import (
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"server/endpoints"
	"strings"
)

const dataDir = "./data"

type FileStorage struct{}

func safePath(base, id string) (string, error) {
	p := filepath.Join(base, filepath.Clean(id)+".bin")
	if !strings.HasPrefix(p, filepath.Clean(base)+string(os.PathSeparator)) {
		return "", fmt.Errorf("invalid id: path traversal detected")
	}
	return p, nil
}

func (fs FileStorage) GetFile(id string) ([]byte, error) {
	p, err := safePath(dataDir, id)
	if err != nil {
		return nil, err
	}
	return os.ReadFile(p)
}

func (fs FileStorage) ListFiles() ([]string, error) {
	entries, err := os.ReadDir(dataDir)
	if err != nil {
		if os.IsNotExist(err) {
			return []string{}, nil
		}
		return nil, err
	}
	var names []string
	for _, e := range entries {
		if !e.IsDir() && filepath.Ext(e.Name()) == ".bin" {
			names = append(names, strings.TrimSuffix(e.Name(), ".bin"))
		}
	}
	return names, nil
}

func (fs FileStorage) StoreSaveGameState(id string, data []byte) error {
	if err := os.MkdirAll(dataDir, 0755); err != nil {
		return err
	}
	p, err := safePath(dataDir, id)
	if err != nil {
		return err
	}
	return os.WriteFile(p, data, 0644)
}

func main() {
	store := FileStorage{}
	e := endpoints.GetEndpoints()

	mux := http.NewServeMux()
	for path, handler := range e {
		h := handler
		mux.HandleFunc(path, func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Access-Control-Allow-Origin", "*")
			h(w, r, store)
		})
	}

	addr := "127.0.0.1:8080"
	fmt.Printf("Local dev server listening on %s\n", addr)
	if err := http.ListenAndServe(addr, mux); err != nil {
		fmt.Fprintf(os.Stderr, "server error: %v\n", err)
		os.Exit(1)
	}
}
