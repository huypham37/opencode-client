package main

import (
	"context"
	"fmt"
	"log"
	"os"
)

func main() {
	if len(os.Args) < 2 {
		printUsage()
		os.Exit(1)
	}

	command := os.Args[1]

	switch command {
	case "init":
		if err := InitConfig(); err != nil {
			log.Fatalf("Failed to initialize config: %v", err)
		}
	case "config":
		if len(os.Args) < 3 {
			if err := ShowConfig(); err != nil {
				log.Fatalf("Failed to show config: %v", err)
			}
		} else if os.Args[2] == "set" && len(os.Args) == 5 {
			if err := SetConfig(os.Args[3], os.Args[4]); err != nil {
				log.Fatalf("Failed to set config: %v", err)
			}
		} else {
			fmt.Println("Usage: opencode-client config [set <key> <value>]")
			os.Exit(1)
		}
	case "models":
		if err := ListModels(); err != nil {
			log.Fatalf("Failed to list models: %v", err)
		}
	case "agents":
		if err := ListAgents(); err != nil {
			log.Fatalf("Failed to list agents: %v", err)
		}
	case "ask":
		if len(os.Args) < 3 {
			log.Fatal("Usage: opencode-client ask <message>")
		}
		runAsk(os.Args[2])
	default:
		printUsage()
		os.Exit(1)
	}
}

func printUsage() {
	fmt.Println("OpenCode Client")
	fmt.Println("\nUsage:")
	fmt.Println("  opencode-client init                    - Initialize config file")
	fmt.Println("  opencode-client config                  - Show current config")
	fmt.Println("  opencode-client config set <key> <val>  - Set config value")
	fmt.Println("  opencode-client models                  - List available models")
	fmt.Println("  opencode-client agents                  - List available agents")
	fmt.Println("  opencode-client ask <message>           - Send message to OpenCode")
	fmt.Println("\nConfig keys:")
	fmt.Println("  model.providerID   - Provider ID (e.g., github-copilot)")
	fmt.Println("  model.modelID      - Model ID (e.g., claude-sonnet-4)")
	fmt.Println("  model.agent        - Agent name (e.g., build, plan)")
	fmt.Println("  server.baseURL     - Server URL (e.g., http://127.0.0.1:4096)")
}

func runAsk(message string) {
	config, err := LoadConfig("")
	if err != nil {
		log.Fatalf("Failed to load config: %v", err)
	}

	cwd, err := os.Getwd()
	if err != nil {
		log.Fatalf("Failed to get current directory: %v", err)
	}

	client := NewClientWithDirectory(config, cwd)

	session, err := client.CreateSession()
	if err != nil {
		log.Fatalf("Failed to create session: %v", err)
	}

	ctx := context.Background()

	err = client.SendMessageStreaming(ctx, session.ID, message,
		func(tool, status, title string) {
			switch status {
			case "running":
				fmt.Printf("\033[90m▶ %s\033[0m", tool)
				if title != "" {
					fmt.Printf(" \033[90m%s\033[0m", title)
				}
				fmt.Println()
			case "completed":
				fmt.Printf("\033[32m✓ %s\033[0m", tool)
				if title != "" {
					fmt.Printf(" \033[90m%s\033[0m", title)
				}
				fmt.Println()
			case "error":
				fmt.Printf("\033[31m✗ %s\033[0m", tool)
				if title != "" {
					fmt.Printf(" \033[90m%s\033[0m", title)
				}
				fmt.Println()
			}
		},
		func(text string) {
			fmt.Println()
			fmt.Println(text)
		},
	)

	if err != nil {
		log.Fatalf("Failed: %v", err)
	}
}
