# ai

[LiteLLM](https://github.com/BerriAI/litellm), the gateway apps use to call language models, the [litellm-operator](https://github.com/home-operations/litellm-operator) that runs it, and [Hermes](https://github.com/NousResearch/hermes-agent), the agent for ops work that uses it.

Documented on the docs site: [ai](../../../docs/content/platforms/kubernetes/apps/ai.md) (how it fits together, the egress policy, what to do before adding a paid provider).

```bash
kubectl -n ai get litellmproxy,litellmmodel   # Ready, and the model count
```
