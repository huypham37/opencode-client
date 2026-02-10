# Changelog

## 2025-12-25

### Added
- Auto-register current directory as project context
  - Client now passes `directory` query parameter to all API calls
  - No need to manually open directory in OpenCode first
  - `oc "question"` works from any directory immediately

- Agent support
  - Added `model.agent` config option
  - Added `agents` command to list available agents
  - Agent is included in message requests

### Changed
- `CreateSession()` no longer requires projectID parameter
- Client uses `NewClientWithDirectory(config, cwd)` to set directory context
- Simplified message flow: get cwd → create session → send message

### Fixed
- Project struct uses `worktree` field (matches OpenCode API)
