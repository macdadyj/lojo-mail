import assert from "node:assert/strict";
import test from "node:test";
import { mapPool } from "./pool.ts";

test("mapPool returns an empty list for no items", async () => {
  assert.deepEqual(await mapPool([], 4, async (item: number) => item), []);
});
