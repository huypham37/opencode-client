package main

import (
	"encoding/json"
	"fmt"
	"os"
)

func InitConfig() error {
	config := DefaultConfig()
	path, _ := getConfigPath()

	if _, err := os.Stat(path); err == nil {
		fmt.Printf("Config file already exists at: %s\n", path)
		return nil
	}

	if err := config.Save(""); err != nil {
		return err
	}

	fmt.Printf("Created config file at: %s\n", path)
	return nil
}

func ShowConfig() error {
	config, err := LoadConfig("")
	if err != nil {
		return err
	}

	data, err := json.MarshalIndent(config, "", "  ")
	if err != nil {
		return err
	}

	fmt.Println(string(data))
	return nil
}

func SetConfig(key, value string) error {
	config, err := LoadConfig("")
	if err != nil {
		return err
	}

	switch key {
	case "model.providerID":
		config.Model.ProviderID = value
	case "model.modelID":
		config.Model.ModelID = value
	case "model.agent":
		config.Model.Agent = value
	case "server.baseURL":
		config.Server.BaseURL = value
	default:
		return fmt.Errorf("unknown config key: %s", key)
	}

	if err := config.Save(""); err != nil {
		return err
	}

	fmt.Printf("Updated %s = %s\n", key, value)
	return nil
}

func ListModels() error {
	config, err := LoadConfig("")
	if err != nil {
		return err
	}

	client := NewClientWithConfig(config)

	resp, err := client.httpClient.Get(client.baseURL + "/provider")
	if err != nil {
		return err
	}
	defer resp.Body.Close()

	var providers struct {
		All []struct {
			ID     string `json:"id"`
			Name   string `json:"name"`
			Models map[string]struct {
				ID     string `json:"id"`
				Name   string `json:"name"`
				Status string `json:"status"`
			} `json:"models"`
		} `json:"all"`
	}

	if err := json.NewDecoder(resp.Body).Decode(&providers); err != nil {
		return err
	}

	fmt.Println("Available Models:")
	for _, provider := range providers.All {
		fmt.Printf("\nProvider: %s (%s)\n", provider.Name, provider.ID)
		for _, model := range provider.Models {
			status := ""
			if model.Status == "active" {
				status = " ✓"
			} else if model.Status == "deprecated" {
				status = " ⚠"
			}
			fmt.Printf("  - %s (%s)%s\n", model.Name, model.ID, status)
		}
	}

	return nil
}

func ListAgents() error {
	config, err := LoadConfig("")
	if err != nil {
		return err
	}

	client := NewClientWithConfig(config)

	resp, err := client.httpClient.Get(client.baseURL + "/agent")
	if err != nil {
		return err
	}
	defer resp.Body.Close()

	var agents []struct {
		Name        string `json:"name"`
		Description string `json:"description"`
		Mode        string `json:"mode"`
		Default     bool   `json:"default"`
		Hidden      bool   `json:"hidden"`
	}

	if err := json.NewDecoder(resp.Body).Decode(&agents); err != nil {
		return err
	}

	fmt.Println("Available Agents:")
	for _, agent := range agents {
		if agent.Hidden {
			continue
		}
		defaultMark := ""
		if agent.Default {
			defaultMark = " (default)"
		}
		fmt.Printf("\n%s [%s]%s\n", agent.Name, agent.Mode, defaultMark)
		if agent.Description != "" {
			fmt.Printf("  %s\n", agent.Description)
		}
	}

	return nil
}

func getConfigPath() (string, error) {
	home, err := os.UserHomeDir()
	if err != nil {
		return "", err
	}
	return home + "/.opencode-client.json", nil
}
