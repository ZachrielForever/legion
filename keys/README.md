# Legion fleet image-signing public key

`cosign.pub` is the canonical public half of the shared Legion keypair generated locally by the repository owner on 2026-12-26. The private key and its password are stored only in the GitHub Actions secrets `SIGNING_SECRET` and `COSIGN_PASSWORD`; neither value belongs in git.

- Public-key DER SHA-256: `b6acf39401e71aa26e77cf6b2b78f0a85b7c3e8a28cbf802b70c9ecd18f4bb61`
- Public-key PEM SHA-256: `13817a95b95d250b3d284edd7aa98e21aeb46377c6856b1c4486863cae60199e`
- Lorica convenience copy: `lorica/keys/lorica-cosign.pub`

The root and Lorica copies must remain byte-identical. Future rotations must update both copies, these fingerprints, and the Lorica provenance document together.

## Shared-key workflows

The following workflows read `SIGNING_SECRET` and `COSIGN_PASSWORD` when signing:

- `.github/workflows/build.yml`
- `.github/workflows/build-dominus.yml`
- `.github/workflows/build-helius.yml`
- `.github/workflows/build-horreum.yml`
- `.github/workflows/build-lorica.yml`
- `.github/workflows/build-lorica-testing.yml`
- `.github/workflows/build-lorica-unstable.yml`
- `.github/workflows/build-lumen.yml`
- `.github/workflows/build-memoria.yml`
- `.github/workflows/build-solutio.yml`
- `.github/workflows/build-talos.yml`
- `.github/workflows/build-turma.yml`
- `.github/workflows/build-vesta.yml`
- `.github/workflows/build-vigil.yml`
- `.github/workflows/build-vox.yml`

`.github/workflows/build-solutio-distrobox.yml` does not reference the shared `SIGNING_SECRET` and is outside this key rotation's scope.

## Verification and rotation limits

Verify each newly built image by its exact digest, never only by a mutable tag:

```bash
IMAGE=lorica
DIGEST=sha256:<NEW_DIGEST>
cosign verify --key keys/cosign.pub "ghcr.io/zachrielforever/${IMAGE}@${DIGEST}"
```

The expected public-key fingerprint must match the DER SHA-256 above. Do not use a key extracted from the signature bundle being verified, trust-all identity settings, or disabled transparency-log/SCT checks.

This rotation establishes provenance for **new** signatures only. It does not retroactively verify images signed by the unavailable previous key, including Lorica digest `sha256:221979c37a3ddcbd7bdb59b6a4057da451d678f948e52ab139640fe90f137b0d`. Any digest pushed by a run whose signing step failed must be treated as unsigned until it is explicitly re-signed and verified.
