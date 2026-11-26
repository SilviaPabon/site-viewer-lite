import awsLambdaFastify from "@fastify/aws-lambda";
import { SSMClient, GetParameterCommand } from "@aws-sdk/client-ssm";
import { buildApp } from "./app.js";
import { DATA_DIR } from "./modules/core/config.js";
import { createUserJsonRepository } from "./modules/auth/infra/user-json-repository.js";
import { createProjectJsonRepository } from "./modules/projects/infra/project-json-repository.js";
import { createSpaceJsonRepository } from "./modules/spaces/infra/space-json-repository.js";
import { createSignedCloudStore } from "./modules/point-cloud/infra/signed-cloud-store.js";
import { createMemoryIssueRepository } from "./modules/issues/infra/memory-issue-repository.js";

// AWS entry point: same app as server.ts, but Lambda calls the handler instead of opening a port.
// This part runs once per cold start; later requests reuse the app.

// Both values come from Terraform. Missing config must stop the start, not fail later per request.
const { CLOUD_KEY_PAIR_ID, CLOUD_KEY_PARAM } = process.env;
if (!CLOUD_KEY_PAIR_ID || !CLOUD_KEY_PARAM) {
  throw new Error("CLOUD_KEY_PAIR_ID and CLOUD_KEY_PARAM are required");
}
// The private key lives encrypted in SSM; it is read once and kept only in memory.
const { Parameter } = await new SSMClient({}).send(
  new GetParameterCommand({ Name: CLOUD_KEY_PARAM, WithDecryption: true }),
);
if (!Parameter?.Value)
  throw new Error(`SSM parameter ${CLOUD_KEY_PARAM} is empty`);

const app = buildApp({
  users: await createUserJsonRepository(DATA_DIR),
  projects: await createProjectJsonRepository(DATA_DIR),
  spaces: createSpaceJsonRepository(DATA_DIR),
  // Clouds live in S3 behind CloudFront; the API only answers with a signed link.
  clouds: createSignedCloudStore({
    keyPairId: CLOUD_KEY_PAIR_ID,
    privateKey: Parameter.Value,
  }),
  issues: createMemoryIssueRepository(),
});

export const handler = awsLambdaFastify(app);
await app.ready();
