# Portable sync phase 1

## Current scope
Explicit manual exchange of favorite plain text. On both machines use the same 32-byte private key file, transferred separately over a trusted channel. Never place this key in a shared/cloud folder. Generate once, then select it when sending or receiving. Choose an accessible SMB share for LAN/Wi-Fi or a folder synchronized by your own cloud/VPN solution for Internet transfer. Do not expose SMB directly to the public Internet. No built-in Internet relay, service account, or auto-discovery yet. Export a new file name on Windows. Import adds favorites without deleting local items or overwriting the system clipboard. Do not favorite or export secrets. The existing Mac-only JSON sync is unencrypted and separate.

## Wire format
4 ASCII bytes OCP1 (also AES-GCM AAD), 12-byte random nonce, ciphertext, 16-byte authentication tag. AES-256-GCM, raw 32-byte random shared key. Payload is 1–1000 UTF-16LE nonempty strings, each prefixed by its uint32 little-endian byte count, no NUL characters, total <=4 MiB. No compression. Reject invalid tag, bad format or oversize before merge. No machine IDs or metadata. Shared key is bearer access: revocation requires generating a new key and removing old packets; replay and delete propagation are not provided in this phase.

## Test gate
Both native self-tests must pass known-answer decryption, round-trip and tamper rejection. Then exchange Vietnamese text between physical Mac and Windows on SMB and a remote synced folder, test wrong key, interrupted file transfer and repeat import. Do not mark Stable until verified.

## Next
Secure key storage, authenticated device pairing, background direct LAN transport and reconnect, then Internet P2P/relay and richer format support. No public relay without explicit operating limits.
