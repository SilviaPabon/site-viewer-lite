import { createSign } from "node:crypto";
import path from "node:path";
import type { CloudStore } from "../domain/cloud.js";

// AWS adapter: the API has already authorised the user; this only issues a short-lived
// CloudFront signed URL for that one file. CloudFront checks the signature, never the user.
export function createSignedCloudStore(opts: {
  keyPairId: string; // id of the public key CloudFront trusts
  privateKey: string; // PEM, loaded from SSM at cold start; never in git
  ttlSeconds?: number;
  now?: () => number; // ms, for tests
}): CloudStore {
  const ttl = opts.ttlSeconds ?? 30;
  const now = opts.now ?? Date.now;

  return {
    async locate(fileName) {
      // The name comes from projects.json; basename is a second guard against "../".
      const file = encodeURIComponent(path.basename(fileName));
      const expires = Math.floor(now() / 1000) + ttl;
      // Valid on any CloudFront host, but only for this file and only until it expires.
      const policy = JSON.stringify({
        Statement: [
          {
            Resource: `https://*/clouds/${file}`,
            Condition: { DateLessThan: { "AWS:EpochTime": expires } },
          },
        ],
      });
      const signature = createSign("RSA-SHA1")
        .update(policy)
        .sign(opts.privateKey);
      const query = new URLSearchParams({
        Policy: toCloudFrontBase64(Buffer.from(policy)),
        Signature: toCloudFrontBase64(signature),
        "Key-Pair-Id": opts.keyPairId,
      });
      // Relative URL: same origin as the viewer, so no CORS and the browser follows it on its own.
      return { kind: "redirect", url: `/clouds/${file}?${query}` };
    },
  };
}

// CloudFront's URL-safe base64: + → -, = → _, / → ~
const toCloudFrontBase64 = (b: Buffer) =>
  b
    .toString("base64")
    .replace(/\+/g, "-")
    .replace(/=/g, "_")
    .replace(/\//g, "~");
