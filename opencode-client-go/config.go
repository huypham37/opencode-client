package main

import (
	"encoding/json"
	"os"
	"path/filepath"
)

type Config struct {
	Server   ServerConfig   `json:"server"`
	Model    ModelConfig    `json:"model"`
	Behavior BehaviorConfig `json:"behavior"`
}

type ServerConfig struct {
	BaseURL string `json:"baseURL"`
	Timeout int    `json:"timeout"` // in seconds
}

type ModelConfig struct {
	ProviderID string `json:"providerID"`
	ModelID    string `json:"modelID"`
	Agent      string `json:"agent,omitempty"`
}

type BehaviorConfig struct {
	PollInterval int `json:"pollInterval"` // in seconds
	MaxRetries   int `json:"maxRetries"`
	Verbose      bool `json:"verbose"`
}

func DefaultConfig() *Config {
	return &Config{
		Server: ServerConfig{
			BaseURL: "http://127.0.0.1:4096",
			Timeout: 30,
		},
		Model: ModelConfig{
			ProviderID: "github-copilot",
			ModelID:    "claude-sonnet-4",
			Agent:      "build",
		},
		Behavior: BehaviorConfig{
			PollInterval: 1,
			MaxRetries:   60,
			Verbose:      false,
		},
	}
}

func LoadConfig(path string) (*Config, error) {
	if path == "" {
		home, err := os.UserHomeDir()
		if err != nil {
			return nil, err
		}
		path = filepath.Join(home, ".opencode-client.json")
	}

	data, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return DefaultConfig(), nil
		}
		return nil, err
	}

	var config Config
	if err := json.Unmarshal(data, &config); err != nil {
		return nil, err
	}

	return &config, nil
}

func (c *Config) Save(path string) error {
	if path == "" {
		home, err := os.UserHomeDir()
		if err != nil {
			return err
		}
		path = filepath.Join(home, ".opencode-client.json")
	}

	data, err := json.MarshalIndent(c, "", "  ")
	if err != nil {
		return err
	}

	return os.WriteFile(path, data, 0644)
}
