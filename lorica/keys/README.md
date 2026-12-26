# Lorica image-signing public key

`lorica-cosign.pub` is the public half of a keypair generated locally by the repository owner on 2026-12-26. The private key is stored outside git and was supplied to GitHub Actions as the repository secret `SIGNING_SECRET` before this provenance change was submitted. Its password is supplied to signing workflows as `COSIGN_PASSWORD`. The fleet-canonical public key is `keys/cosign.pub`; this Lorica file is an identical convenience copy.

- Public-key DER SHA-256: `b6acf39401e71aa26e77cf6b2b78f0a85b7c3e8a28cbf802b70c9ecd18f4bb61`
- Public-key PEM SHA-256: `13817a95b95d250b3d284edd7aa98e21aeb46377c6856b1c4486863cae60199e`
- Signing workflows: `.github/workflows/build-lorica.yml` and the other shared-key workflows listed in `keys/README.md`
- Rotation reason: the previous Lorica private key and independent public-key provenance were unavailable.

This rotation establishes provenance for **new** Lorica builds. It does **not** retroactively verify the previous image digest `sha256:221979c37a3ddcbd7bdb59b6a4057da451d678f948e52ab139640fe90f137b0d`; that digest must not be represented as verified by this key.

Verify a newly built image by its exact digest, never only by the mutable `stable` tag:

```bash
cosign verify \
  --key lorica/keys/lorica-cosign.pub \
  ghcr.io/zachrielforever/lorica@sha256:<NEW_DIGEST>
```

The expected public-key fingerprint must match the DER SHA-256 above. Do not use a key extracted from the signature bundle being verified, trust-all identity settings, or disabled transparency-log/SCT checks.
