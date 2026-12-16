# Contributing

Pull requests and issue reports are welcome.

## Local Development

### Building and Testing an Operand Image

```bash
docker build \
  --target operand \
  --build-arg PG_MAJOR=17 \
  --build-arg PG_FLAVOR=standard \
  --build-arg OS_CODENAME=bookworm \
  -t local/cnpg-tsdb:pg17 .

./scripts/smoke-test.sh local/cnpg-tsdb:pg17 17
```

### Building and Testing the PG 18 Image Volume Extension

```bash
docker build \
  --target extension \
  --build-arg PG_MAJOR=18 \
  --build-arg PG_FLAVOR=minimal \
  --build-arg OS_CODENAME=trixie \
  -t local/cnpg-tsdb-ext:pg18 .

./scripts/smoke-test-extension.sh local/cnpg-tsdb-ext:pg18 18 trixie
```

### Validating YAML and Shell Scripts

```bash
bash -n cluster-setup.sh initialize-db.sh scripts/*.sh
yamllint kubernetes/ .github/workflows/
```

## Pull Request Guidelines

- Keep `Dockerfile` changes compatible with both `amd64` and `arm64`, and both `operand` and `extension` build targets.
- Any change affecting extensions, shared libraries, or upgrade retention must pass both the smoke tests and the `kind` + CloudNativePG E2E workflow.
- Keep comments concise and focused on why a setting or workaround exists rather than restating obvious commands.
