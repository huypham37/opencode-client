# OpenCode Go Client

A minimal Go client for the OpenCode server API with configuration support.

## Setup

```bash
go mod tidy
go build -o opencode-client
```

## Configuration

Initialize config file:
```bash
./opencode-client init
```

This creates `~/.opencode-client.json` with default settings:
```json
{
  "server": {
    "baseURL": "http://127.0.0.1:4096",
    "timeout": 30
  },
  "model": {
    "providerID": "github-copilot",
    "modelID": "claude-sonnet-4"
  },
  "behavior": {
    "pollInterval": 1,
    "maxRetries": 60,
    "verbose": false
  }
}
```

## Usage

Start the OpenCode server:
```bash
opencode serve --port 4096
```

### Commands

**Initialize config:**
```bash
./opencode-client init
```

**Show current config:**
```bash
./opencode-client config
```

**Set config values:**
```bash
./opencode-client config set model.modelID claude-sonnet-4.5
./opencode-client config set model.providerID github-copilot
./opencode-client config set server.baseURL http://127.0.0.1:4096
```

**List available models:**
```bash
./opencode-client models
```

**Ask a question:**
```bash
./opencode-client ask "List all files in the current directory"
```

## Examples

```bash
# Initialize config
./opencode-client init

# List all available models
./opencode-client models

# Change to a different model
./opencode-client config set model.modelID gpt-5-codex

# Ask a question
./opencode-client ask "How do I copy a folder in Linux?"
```

## Configuration Options

### Server
- `server.baseURL` - OpenCode server URL (default: `http://127.0.0.1:4096`)
- `server.timeout` - HTTP timeout in seconds (default: `30`)

### Model
- `model.providerID` - Provider ID (e.g., `github-copilot`, `anthropic`, `openai`)
- `model.modelID` - Model ID (e.g., `claude-sonnet-4`, `gpt-5-codex`)

### Behavior
- `behavior.pollInterval` - Polling interval in seconds (default: `1`)
- `behavior.maxRetries` - Max retry attempts (default: `60`)
- `behavior.verbose` - Show verbose output (default: `false`)

## Pipeline

The client performs:
1. Loads configuration from `~/.opencode-client.json`
2. Retrieves available projects
3. Creates a new session
4. Sends a message with configured model
5. Polls for the response
6. Displays the response
