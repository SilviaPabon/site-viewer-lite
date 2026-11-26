import { describe, it, expect, beforeAll } from "vitest";
import { createVerify, generateKeyPairSync } from "node:crypto";
import { buildApp } from "../../app.js";
import { DATA_DIR } from "../core/config.js";
import { createUserJsonRepository } from "../auth/infra/user-json-repository.js";
import { createProjectJsonRepository } from "../projects/infra/project-json-repository.js";
import { createSpaceJsonRepository } from "../spaces/infra/space-json-repository.js";
import { createSignedCloudStore } from "./infra/signed-cloud-store.js";
import { createMemoryIssueRepository } from "../issues/infra/memory-issue-repository.js";
import { auth } from "../../test-utils.js";

// Same access rules as cloud.http.test.ts, with the AWS adapter plugged in instead of the disk one.
describe("point cloud with the signed (AWS) adapter", () => {
  const keys = generateKeyPairSync("rsa", { modulusLength: 2048 });
  const NOW = 1_800_000_000_000; // fixed clock, ms
  let app: Awaited<ReturnType<typeof buildApp>>;

  beforeAll(async () => {
    app = buildApp({
      users: await createUserJsonRepository(DATA_DIR),
      projects: await createProjectJsonRepository(DATA_DIR),
      spaces: createSpaceJsonRepository(DATA_DIR),
      clouds: createSignedCloudStore({
        keyPairId: "KTEST",
        privateKey: keys.privateKey
          .export({ type: "pkcs8", format: "pem" })
          .toString(),
        now: () => NOW,
      }),
      issues: createMemoryIssueRepository(),
    });
  });

  const get = (id: string, token: string) =>
    app.inject({ url: `/api/projects/${id}/cloud`, headers: auth(token) });

  const fromCloudFrontBase64 = (s: string) =>
    Buffer.from(
      s.replace(/-/g, "+").replace(/_/g, "=").replace(/~/g, "/"),
      "base64",
    );

  it("own project → 302 to a signed URL for that one file, never stored", async () => {
    const res = await get("1201-30001", "acme-token");
    expect(res.statusCode).toBe(302);
    expect(res.headers["cache-control"]).toBe("no-store");

    const url = new URL(String(res.headers.location), "https://viewer.test");
    expect(url.pathname).toBe("/clouds/1201-30001.pts");
    expect(url.searchParams.get("Key-Pair-Id")).toBe("KTEST");

    const policy = fromCloudFrontBase64(url.searchParams.get("Policy")!);
    expect(JSON.parse(policy.toString())).toEqual({
      Statement: [
        {
          Resource: "https://*/clouds/1201-30001.pts",
          Condition: { DateLessThan: { "AWS:EpochTime": NOW / 1000 + 30 } },
        },
      ],
    });
    // CloudFront accepts it only if the signature matches the public key.
    const valid = createVerify("RSA-SHA1")
      .update(policy)
      .verify(
        keys.publicKey,
        fromCloudFrontBase64(url.searchParams.get("Signature")!),
      );
    expect(valid).toBe(true);
  });

  it("rule 4: another client's cloud looks exactly like a missing project, and gets no URL", async () => {
    const foreign = await get("1201-30001", "brick-token");
    const missing = await get("9999-99999", "brick-token");
    expect(foreign.statusCode).toBe(404);
    expect(foreign.headers.location).toBeUndefined();
    expect(foreign.body).toBe(missing.body);
  });

  it("project without cloud → 404", async () => {
    expect((await get("0980-41007", "brick-token")).statusCode).toBe(404);
  });

  it("no token → 401, no URL", async () => {
    const res = await app.inject({ url: "/api/projects/1201-30001/cloud" });
    expect(res.statusCode).toBe(401);
    expect(res.headers.location).toBeUndefined();
  });
});
