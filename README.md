# Personal Mornye extension registry

`mornye-registry/registry.json` mirrors the official unified Mornye catalog,
including the Python utilities, with one override: `qobuz-web` points at the
public-search-first package. A daily GitHub Action refreshes the other entries
so their automatic updates continue. The local Qobuz package is pinned until
it is rebuilt deliberately; upstream Qobuz fixes will not automatically land
in this fork.

Registry URL for Mornye:

```text
https://raw.githubusercontent.com/vincentt-cmd/mornye-registry/main/mornye-registry/registry.json
```

The extension's own custom endpoint still needs to be set to
`http://127.0.0.1:8003` in Mornye and the local adapter must remain running.
Use only this registry URL in Mornye; adding the official registry alongside
it may install the official qobuz-web package over the fork.

To restore the official extension later, remove this registry, add the
official unified registry, and allow Mornye to update its extensions.
