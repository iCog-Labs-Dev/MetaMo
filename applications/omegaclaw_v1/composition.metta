;; Common application composition for live startup and offline fixtures.
;; Imports define functions and allocate module-owned state once. This module
;; does not initialize a task, restore persistence, or start a channel.
!(import! &self (library lib_import))

!(import! &self (library MetaMo core/config))
!(import! &self (library MetaMo applications/omegaclaw_v1/openpsi_config))
!(import! &self (library MetaMo core/state))
!(import! &self (library MetaMo core/state_accessors))
!(import! &self (library MetaMo core/helper))
!(import! &self (library MetaMo core/helpers.py))
!(import! &self (library MetaMo category/functors))
!(import! &self (library MetaMo category/bimonad))
!(import! &self (library MetaMo dynamics/stability))
!(import! &self (library MetaMo dynamics/coherence))

!(import! &self (library MetaMo main/main))
!(import! &self (library MetaMo core/registry))
!(import! &self (library MetaMo applications/omegaclaw_v1/utils))
!(import! &self (library MetaMo applications/omegaclaw_v1/registry))
;; Pure typed readers precede triggers; mode definitions precede policy gates.
!(import! &self (library MetaMo applications/omegaclaw_v1/factual_signals))
!(import! &self (library MetaMo applications/omegaclaw_v1/adapter))
!(import! &self (library MetaMo applications/omegaclaw_v1/mode_layer))
;; Signal extraction calls bundle accessors; compile those before its definitions.
!(import! &self (library MetaMo applications/omegaclaw_v1/context_integration))
!(import! &self (library MetaMo applications/omegaclaw_v1/host/host_maintenance))
!(import! &self (library MetaMo applications/omegaclaw_v1/signals))
!(import! &self (library MetaMo applications/omegaclaw_v1/omegaclaw_appraisal))
!(import! &self (library MetaMo applications/omegaclaw_v1/homeostasis))
!(import! &self (library MetaMo applications/omegaclaw_v1/resurfacing))
!(import! &self (library MetaMo applications/omegaclaw_v1/host/commitments))
!(import! &self (library MetaMo applications/omegaclaw_v1/host/host_continuation))
!(import! &self (library MetaMo applications/omegaclaw_v1/channel_outcomes))
!(import! &self (library MetaMo applications/omegaclaw_v1/host/host_completion))
!(import! &self (library MetaMo applications/omegaclaw_v1/host/host_relation_verification))
!(import! &self (library MetaMo applications/omegaclaw_v1/task_lifecycle))
!(import! &self (library MetaMo applications/omegaclaw_v1/candidate_selection))
!(import! &self (library MetaMo applications/omegaclaw_v1/host/operation_selection))
!(import! &self (library MetaMo applications/omegaclaw_v1/signal_observations))
!(import! &self (library MetaMo applications/omegaclaw_v1/omegaclaw_decision))
!(import! &self (library MetaMo applications/omegaclaw_v1/trace))
;; Proposal adapters and inference are opt-in extensions. The native loop
;; does not load reasoner functions, audit spaces, or engine state.
!(import! &self (library MetaMo applications/omegaclaw_v1/persistence))
!(import! &self (library MetaMo applications/omegaclaw_v1/bridge))
