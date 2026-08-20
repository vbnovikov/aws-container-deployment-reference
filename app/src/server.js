"use strict";

const http = require("node:http");
const process = require("node:process");

const port = Number.parseInt(process.env.PORT || "3000", 10);
const startedAt = new Date();

function sendJson(response, statusCode, body) {
  const payload = JSON.stringify(body);

  response.writeHead(statusCode, {
    "content-type": "application/json; charset=utf-8",
    "cache-control": "no-store",
    "content-length": Buffer.byteLength(payload)
  });
  response.end(payload);
}

function handleRequest(request, response) {
  const url = new URL(request.url, `http://${request.headers.host || "localhost"}`);

  if (request.method !== "GET") {
    sendJson(response, 405, { error: "method_not_allowed" });
    return;
  }

  if (url.pathname === "/") {
    sendJson(response, 200, {
      service: "demo-app",
      message: "Container deployment reference application"
    });
    return;
  }

  if (url.pathname === "/health") {
    sendJson(response, 200, {
      status: "ok",
      service: "demo-app",
      startedAt: startedAt.toISOString(),
      uptimeSeconds: Math.round(process.uptime())
    });
    return;
  }

  sendJson(response, 404, { error: "not_found" });
}

const server = http.createServer(handleRequest);

server.listen(port, "0.0.0.0", () => {
  console.log(`demo-app listening on port ${port}`);
});

function shutdown(signal) {
  console.log(`${signal} received, shutting down`);

  const forceExit = setTimeout(() => {
    console.error("Timed out waiting for active connections to close");
    process.exit(1);
  }, 10000);
  forceExit.unref();

  server.close((error) => {
    if (error) {
      console.error(error);
      process.exit(1);
    }

    process.exit(0);
  });
}

process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));
