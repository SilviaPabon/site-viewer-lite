import awsLambdaFastify from "@fastify/aws-lambda";
import { buildApp } from "./app.js";
import { DATA_DIR } from "./modules/core/config.js";
import { createUserJsonRepository } from "./modules/auth/infra/user-json-repository.js";
import { createProjectJsonRepository } from "./modules/projects/infra/project-json-repository.js";
import { createSpaceJsonRepository } from "./modules/spaces/infra/space-json-repository.js";
import { createCloudFileStore } from "./modules/point-cloud/infra/cloud-file-store.js";
import { createMemoryIssueRepository } from "./modules/issues/infra/memory-issue-repository.js";

// AWS entry point: same app as server.ts, but Lambda calls the handler instead of opening a port.
// This part runs once per cold start; later requests reuse the app.
const app = buildApp({
  users: await createUserJsonRepository(DATA_DIR),
  projects: await createProjectJsonRepository(DATA_DIR),
  spaces: createSpaceJsonRepository(DATA_DIR),
  // The package carries no .pts files yet, so every cloud answers 404 until the signed store exists.
  clouds: createCloudFileStore(DATA_DIR),
  issues: createMemoryIssueRepository(),
});

export const handler = awsLambdaFastify(app);
await app.ready();
