# smolagents-cl Roadmap

This document tracks the implementation progress of the Common Lisp port of smolagents.
The goal is to achieve close 1:1 correspondence with the Python original.

## Phase 1: Core Foundation (Current)

### Completed
- [x] Project structure (ASDF system, packages)
- [x] `utils` module - Error hierarchy, JSON parsing, code extraction, rate limiting, retrying
- [x] `monitoring` module - TokenUsage, Timing, LogLevel, AgentLogger, Monitor
- [x] `models` module - MessageRole, ChatMessage, ChatMessageToolCall, Model base class
- [x] `memory` module - ToolCall, MemoryStep types, AgentMemory, CallbackRegistry
- [x] `tools` module - Tool base class, validation, serialization
- [x] `default-tools` module - FinalAnswerTool
- [x] `agents` module - MultiStepAgent, ToolCallingAgent (placeholder), CodeAgent (stub)
- [x] Test suite for all modules (FiveAM)
- [x] Architecture Decision Records (ADRs)
- [x] CI workflow for automated testing

### In Progress
- [ ] Verify all tests pass with SBCL
- [ ] Fix any compilation issues

## Phase 2: Model Providers

- [ ] OpenAI model provider (API client using dexador)
- [ ] Anthropic model provider (Claude API)
- [ ] LiteLLM-compatible interface
- [ ] Model streaming support (ChatMessageStreamDelta)
- [ ] Model registry (MODEL_REGISTRY equivalent)

## Phase 3: Code Execution

- [ ] CL expression evaluator (equivalent to LocalPythonExecutor)
  - Sandboxed evaluation environment
  - Package/function allowlisting
  - Variable state management
- [ ] Integrate code execution with CodeAgent
- [ ] `fix-final-answer-code` equivalent

## Phase 4: Additional Tools

- [ ] DuckDuckGoSearchTool equivalent (web search)
- [ ] VisitWebpageTool equivalent (web content fetching)
- [ ] UserInputTool (interactive input)
- [ ] PythonInterpreterTool equivalent
- [ ] Tool validation (tool_validation.py equivalent)

## Phase 5: Serialization & Hub

- [ ] Agent serialization (save/load)
- [ ] Tool serialization (push/pull to Hub)
- [ ] YAML prompt template loading
- [ ] Agent-from-Hub loading

## Phase 6: Advanced Features

- [ ] Multi-agent hierarchies (managed agents full support)
- [ ] Planning step generation
- [ ] Streaming output
- [ ] Gradio UI equivalent (maybe CLOG or Hunchentoot web UI)
- [ ] MCP client support
- [ ] Remote executors (E2B, Docker, etc.)

## Phase 7: Polish & Documentation

- [ ] Full API documentation
- [ ] Tutorial / Guided tour
- [ ] Example scripts
- [ ] Performance benchmarks vs Python
- [ ] Comprehensive error messages

---

## Notes for Future Improvement

### Architectural Improvements Over Python
1. **Condition/Restart system**: CL's condition system could enable much more
   sophisticated error recovery than Python's try/except. For example, restarts
   could allow the user to interactively fix tool arguments or retry with
   different parameters.

2. **Macro-based tool definition**: Instead of Python's `@tool` decorator,
   a CL macro like `(deftool name ...)` could generate the class, validation,
   and serialization code automatically.

3. **CLOS method combinations**: Could be used to add before/after/around
   methods for logging, validation, and monitoring without explicit code.

4. **Reader macros**: Could provide a DSL for agent definition that's more
   concise than the Python equivalent.

5. **Compile-time type checking**: SBCL's type inference could catch more
   errors at compile time than Python's runtime type checking.

### Performance Notes
- SBCL compiles to native code, which could make the CL port significantly
  faster than Python for CPU-bound operations (code parsing, JSON handling)
- The bottleneck will always be the LLM API calls, so agent execution time
  differences between CL and Python will be negligible in practice
- Consider using `bordeaux-threads` for concurrent tool execution

### Known Limitations
- No Rich library equivalent for terminal formatting (using simple text)
- No Jinja2 equivalent (using simple string substitution; consider cl-template)
- No PIL/Pillow equivalent for image handling (consider opticl)
- No torch/numpy equivalent (consider numcl or magicl)
