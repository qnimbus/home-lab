# ai

[LiteLLM](https://github.com/BerriAI/litellm), the gateway apps use to call language models, and the [litellm-operator](https://github.com/home-operations/litellm-operator) that runs it.

Documented on the docs site: [ai](../../../docs/content/kubernetes/apps/ai.md) (how it fits together, the egress policy, what to do before adding a paid provider).

```bash
kubectl -n ai get litellmproxy,litellmmodel   # Ready, and the model count
```
