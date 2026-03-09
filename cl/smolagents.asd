;;;; smolagents.asd --- ASDF system definition for smolagents-cl
;;;;
;;;; Copyright 2024 The HuggingFace Inc. team. All rights reserved.
;;;; Copyright 2024 Ben Zinc <benzwick@gmail.com>
;;;;
;;;; Licensed under the Apache License, Version 2.0 (the "License");
;;;; you may not use this file except in compliance with the License.
;;;; You may obtain a copy of the License at
;;;;
;;;;     http://www.apache.org/licenses/LICENSE-2.0
;;;;
;;;; Unless required by applicable law or agreed to in writing, software
;;;; distributed under the License is distributed on an "AS IS" BASIS,
;;;; WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
;;;; See the License for the specific language governing permissions and
;;;; limitations under the License.
;;;;
;;;; This is the Common Lisp port of the Python smolagents library.
;;;; The structure mirrors the original Python package as closely as possible
;;;; to facilitate comparison and maintenance.
;;;;
;;;; Module dependency order (matches Python import order):
;;;;   utils -> monitoring -> models -> memory -> tools -> default-tools -> agents
;;;;
;;;; See docs/adr/ for Architecture Decision Records explaining key design choices.

(defsystem "smolagents"
  :version "0.1.0"
  :author "Ben Zinc <benzwick@gmail.com>"
  :license "Apache-2.0"
  :description "Common Lisp port of the smolagents library for building AI agents that think in code."
  :long-description "A Common Lisp implementation of smolagents, a library for building
AI agents. This port maintains close correspondence with the original Python implementation
to facilitate comparison and future synchronization."
  :depends-on ("alexandria"           ; General-purpose utilities (similar to Python's stdlib extras)
               "cl-json"              ; JSON parsing/generation (similar to Python's json)
               "dexador"              ; HTTP client (similar to Python's requests)
               "str"                  ; String utilities
               "local-time"           ; Date/time handling (similar to Python's datetime)
               "bordeaux-threads"     ; Threading support (similar to Python's threading)
               "log4cl"               ; Logging framework (similar to Python's logging)
               "cl-ppcre"             ; Regex (similar to Python's re)
               "uuid"                 ; UUID generation (similar to Python's uuid)
               "cl-yaml"              ; YAML parsing (similar to Python's yaml)
               "trivial-types")       ; Type utilities
  :pathname "src"
  :serial t
  :components ((:file "packages")     ; Package definitions (like Python's __init__.py)
               (:file "utils")        ; Utility functions (maps to utils.py)
               (:file "monitoring")   ; Monitoring/logging (maps to monitoring.py)
               (:file "models")       ; LLM model interfaces (maps to models.py)
               (:file "memory")       ; Agent memory management (maps to memory.py)
               (:file "tools")        ; Tool framework (maps to tools.py)
               (:file "default-tools") ; Built-in tools (maps to default_tools.py)
               (:file "agents"))      ; Core agent logic (maps to agents.py)
  :in-order-to ((test-op (test-op "smolagents/tests"))))

(defsystem "smolagents/tests"
  :version "0.1.0"
  :author "Ben Zinc <benzwick@gmail.com>"
  :license "Apache-2.0"
  :description "Test suite for smolagents-cl"
  :depends-on ("smolagents"
               "fiveam")              ; Testing framework (similar to Python's pytest)
  :pathname "tests"
  :serial t
  :components ((:file "package")      ; Test package definition
               (:file "test-utils")   ; Tests for utils module
               (:file "test-monitoring") ; Tests for monitoring module
               (:file "test-models")  ; Tests for models module
               (:file "test-memory")  ; Tests for memory module
               (:file "test-tools")   ; Tests for tools module
               (:file "test-agents")) ; Tests for agents module
  :perform (test-op (op c)
             (symbol-call :fiveam :run! :smolagents-tests)))
