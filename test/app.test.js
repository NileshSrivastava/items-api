const { test, before, after } = require("node:test");
const assert = require("node:assert");
const { createApp } = require("../src/app");

let server;
let base;

before(async () => {
  server = createApp().listen(0);
  await new Promise((resolve) => server.once("listening", resolve));
  base = `http://127.0.0.1:${server.address().port}`;
});

after(() => server.close());

test("GET /health returns ok", async () => {
  const res = await fetch(`${base}/health`);
  assert.strictEqual(res.status, 200);
  const body = await res.json();
  assert.strictEqual(body.status, "ok");
});

test("POST then GET an item", async () => {
  const created = await fetch(`${base}/api/items`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ name: "first" }),
  });
  assert.strictEqual(created.status, 201);
  const item = await created.json();

  const fetched = await fetch(`${base}/api/items/${item.id}`);
  assert.strictEqual(fetched.status, 200);
  assert.deepStrictEqual(await fetched.json(), item);
});

test("POST without name returns 400", async () => {
  const res = await fetch(`${base}/api/items`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({}),
  });
  assert.strictEqual(res.status, 400);
});

test("GET unknown item returns 404", async () => {
  const res = await fetch(`${base}/api/items/9999`);
  assert.strictEqual(res.status, 404);
});
