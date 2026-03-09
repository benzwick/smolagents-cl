# ADR 0005: Logging Strategy

## Status
Accepted

## Date
2026-03-09

## Context
Python smolagents uses two logging mechanisms:
1. Standard `logging` module for developer debugging
2. Rich-based `AgentLogger` for user-facing agent output (formatted panels, code blocks, etc.)

We need a CL equivalent that enables "one-shot debugging" by LLMs like Claude Code.

## Decision
We use a **dual logging approach**:

1. **log4cl** for structured developer logging (DEBUG, INFO, WARN, ERROR)
   - Every function logs its entry/exit at DEBUG level
   - All error conditions are logged at ERROR level
   - Important state transitions are logged at INFO level
   - This enables LLMs to trace execution by reading logs

2. **AgentLogger** struct wrapping a stream for user-facing output
   - Mirrors the Python AgentLogger interface
   - Uses simple text formatting instead of Rich panels
   - Supports the same log levels (OFF, ERROR, INFO, DEBUG)

### Logging Conventions
- Every public function should log its key parameters at DEBUG level
- Every error path should log the error at ERROR level with context
- State transitions (step start, step end, tool call) log at INFO level
- Serialization (to-alist) operations log at DEBUG level

## Consequences
- Verbose logging may impact performance (mitigated by log level filtering)
- log4cl is a required dependency
- Simple text formatting means less visual appeal than Rich output
- But: any developer or LLM can read the logs and understand what happened
