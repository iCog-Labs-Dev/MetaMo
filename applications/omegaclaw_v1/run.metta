!(import! &self (library lib_import))

;; Named packages are resolved by scripts/run-omegaclaw.py. Keep all host
;; imports explicit; startup never clones dependencies while loading modules.
!(import! &self (library OmegaClaw-Core lib_nal))
!(import! &self (library OmegaClaw-Core lib_pln))
!(import! &self (library OmegaClaw-Core lib_llm_ext.py))
!(import! &self (library OmegaClaw-Core src/helper.py))
!(import! &self (library OmegaClaw-Core src/agentverse.py))


!(import! &self (library MetaMo applications/omegaclaw_v1/host/local_channel.py))
!(import! &self (library OmegaClaw-Core channels/irc.py))
!(import! &self (library OmegaClaw-Core channels/mattermost.py))
!(import! &self (library OmegaClaw-Core channels/tg_channel.py))
!(import! &self (library OmegaClaw-Core channels/slack.py))
!(import! &self (library OmegaClaw-Core channels/websearch.py))
!(import! &self (library OmegaClaw-Core src/utils))
!(import! &self (library MetaMo applications/omegaclaw_v1/runtime_support))
!(import! &self (library OmegaClaw-Core src/channels))
!(import! &self (library OmegaClaw-Core src/skills))
!(import! &self (library OmegaClaw-Core src/memory))
!(import! &self (library OmegaClaw-Core src/context))
!(import! &self (library OmegaClaw-Core src/loop))
!(import! &self (library OmegaClaw-Core src/frame_relation.py))
!(import! &self (library petta_lib_chromadb lib_chromadb))

!(import! &self (library MetaMo applications/omegaclaw_v1/composition))
!(import! &self (library MetaMo applications/omegaclaw_v1/host/dispatch))
!(initMetaMoDispatch)
!(import! &self (library MetaMo applications/omegaclaw_v1/host/host_startup))
!(bind! &error (new-state ""))
!(case (initializeHostStartup) (
    (True (motivatedOmegaclaw))
    ($rejection $rejection)
))
