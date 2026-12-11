# ai

[LiteLLM](https://github.com/BerriAI/litellm), the gateway apps use to call language models, the [litellm-operator](https://github.com/home-operations/litellm-operator) that runs it, and [Hermes](https://github.com/NousResearch/hermes-agent), the agent for ops work that uses it.

Documented on the docs site: [AI](../../../docs/content/platforms/kubernetes/ai.md) (how it fits together, the egress policy, what to do before adding a paid provider) and [App Notes → ai](../../../docs/content/platforms/kubernetes/app-notes.md#ai) (per-app gotchas and operating).

```bash
kubectl -n ai get litellmproxy,litellmmodel   # Ready, and the model count
```
