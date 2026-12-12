process.env.NODE_ENV = "test";
process.env.JWT_SECRET = "archie-os-test-jwt-secret-do-not-use-in-prod!!";

import assert from "node:assert/strict";
import { describe, it } from "node:test";
import jwt from "jsonwebtoken";
import { JWT_SECRET, JWT_VERIFY_OPTS } from "./jwtSecret";

describe("jwtSecret", () => {
  it("pins HS256", () => {
    assert.deepEqual(JWT_VERIFY_OPTS.algorithms, ["HS256"]);
    const token = jwt.sign({ sub: "u1", username: "a", role: "user", sid: "s1" }, JWT_SECRET, {
      algorithm: "HS256",
      expiresIn: "1h"
    });
    const decoded = jwt.verify(token, JWT_SECRET, JWT_VERIFY_OPTS) as { sub: string };
    assert.equal(decoded.sub, "u1");
  });

  it("rejects none algorithm", () => {
    const forged = [
      Buffer.from(JSON.stringify({ alg: "none", typ: "JWT" })).toString("base64url"),
      Buffer.from(JSON.stringify({ sub: "u1", sid: "s1" })).toString("base64url"),
      ""
    ].join(".");
    assert.throws(() => jwt.verify(forged, JWT_SECRET, JWT_VERIFY_OPTS));
  });
});
