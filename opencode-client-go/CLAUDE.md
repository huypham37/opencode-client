# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is a Go CLI client for the OpenCode server API. It provides a command-line interface to interact with OpenCode's HTTP endpoints, allowing users to send messages to AI models, manage configurations, and query available providers/models/agents.

## Build and Test

```bash
# Build the binary
go build -o opencode-client

# Run tests
go test -v

# Run specific test
go test -v -run TestCopyFolderCommand
```

## Architecture

### Code Structure

The codebase follows a minimal design with clear separation of concerns:

- **main.go**: CLI entry point and command routing
- **cmd.go**: Command implementations (init, config, models, agents, ask)
- **client.go**: HTTP client and OpenCode API wrapper
- **config.go**: Configuration management (loads from `~/.opencode-client.json`)
- **client_test.go**: Integration tests

### Key Architectural Patterns

**Configuration System**: All settings stored in `~/.opencode-client.json` with three sections:
- `server`: OpenCode server connection details
- `model`: Provider, model, and agent selection
- `behavior`: Client behavior (polling, retries, verbosity)

**Message Flow**: The client uses a polling mechanism because the OpenCode API's `/session/{id}/message` POST endpoint returns immediately (async):
1. Get initial message count
2. POST message to `/session/{id}/message`
3. Poll `/session/{id}/message` GET endpoint until new assistant message appears
4. Extract text content from message parts (messages have `info` + `parts[]` structure)

**API Response Structure**: OpenCode returns messages as `{info: Message, parts: Part[]}`. The client combines text parts into `Message.Content` for convenience.

## OpenCode API Endpoints Used

- `GET /project` - List projects
- `POST /session` - Create session
- `POST /session/{id}/message` - Send message (returns immediately)
- `GET /session/{id}/message` - Get all messages (used for polling)
- `GET /provider` - List providers and models
- `GET /agent` - List available agents

## Configuration Keys

When adding new config options, update:
1. Struct in `config.go` (Config/ServerConfig/ModelConfig/BehaviorConfig)
2. `DefaultConfig()` function
3. `SetConfig()` switch statement in `cmd.go`
4. `printUsage()` in `main.go`

## Testing Notes

The test requires a running OpenCode server on `localhost:4096`. The test sends a real message and validates the response, so it's an integration test rather than a unit test.
