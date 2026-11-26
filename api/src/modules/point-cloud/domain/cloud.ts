// Where a project's point cloud is served from. Implementations decide the storage.
export type CloudLocation =
  | { kind: "file"; dir: string; file: string } // local: the API sends the bytes itself
  | { kind: "redirect"; url: string }; // AWS: a short-lived signed URL served by CloudFront

export interface CloudStore {
  // undefined when this store knows the file does not exist.
  locate(fileName: string): Promise<CloudLocation | undefined>;
}
