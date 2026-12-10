const express = require("express");

function createApp() {
  const app = express();
  app.use(express.json());

  // In-memory store, enough for a demo REST API
  const items = new Map();
  let nextId = 1;

  app.get("/health", (req, res) => {
    res.json({
      status: "ok",
      env: process.env.APP_ENV || "local",
      version: process.env.APP_VERSION || "dev",
    });
  });

  app.get("/api/items", (req, res) => {
    res.json([...items.values()]);
  });

  app.get("/api/items/:id", (req, res) => {
    const item = items.get(Number(req.params.id));
    if (!item) return res.status(404).json({ error: "not found" });
    res.json(item);
  });

  app.post("/api/items", (req, res) => {
    const { name } = req.body || {};
    if (!name) return res.status(400).json({ error: "name is required" });
    const item = { id: nextId++, name };
    items.set(item.id, item);
    res.status(201).json(item);
  });

  app.delete("/api/items/:id", (req, res) => {
    if (!items.delete(Number(req.params.id))) {
      return res.status(404).json({ error: "not found" });
    }
    res.status(204).end();
  });

  return app;
}

module.exports = { createApp };
