#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swiftc -swift-version 5 -o /tmp/seesay-secretary-core-smoke \
  SeeSayAI/AgentEngine/Models.swift \
  SeeSayAI/AgentEngine/Planning.swift \
  SeeSayAI/AgentEngine/Workers.swift \
  SeeSayAI/AgentEngine/Orchestration.swift \
  SeeSayAI/AgentEngine/ModelCallBudget.swift \
  SeeSayAI/AgentEngine/SecretaryPlanning.swift \
  SeeSayAI/AgentEngine/SecretaryReviewing.swift \
  SeeSayAI/AgentEngine/SecretaryEvidence.swift \
  SeeSayAI/AgentEngine/SecretaryTaskStore.swift \
  SeeSayAI/AgentEngine/SecretaryToolPolicy.swift \
  SeeSayAI/AgentEngine/SecretaryRunTelemetry.swift \
  tests/SecretaryCoreSmoke.swift
/tmp/seesay-secretary-core-smoke
