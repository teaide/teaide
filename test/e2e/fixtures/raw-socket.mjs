// A WebSocket client over a bare TCP socket for the security e2e: it sends whatever Origin and path it is told (a
// browser never lets a page forge Origin, so this is how the core's checks are tested), raw oversized frame headers,
// and reads text frames as JSON. Only for 127.0.0.1.
import { connect } from "node:net";
import { randomBytes } from "node:crypto";

const frame = (opcode, payload) => {
  const body = Buffer.from(payload);
  const mask = randomBytes(4);
  const length = body.length;
  const head =
    length < 126
      ? Buffer.from([0x80 | opcode, 0x80 | length])
      : length < 65536
        ? Buffer.from([0x80 | opcode, 0x80 | 126, length >> 8, length & 0xff])
        : Buffer.concat([Buffer.from([0x80 | opcode, 0x80 | 127]), (() => { const size = Buffer.alloc(8); size.writeBigUInt64BE(BigInt(length)); return size; })()]);
  const masked = Buffer.from(body.map((byte, at) => byte ^ mask[at & 3]));
  return Buffer.concat([head, mask, masked]);
};

export const open = ({ port, path, origin, headers = {} }) =>
  new Promise((resolve) => {
    const socket = connect(port, "127.0.0.1");
    let buffer = Buffer.alloc(0);
    let upgraded = null;
    const messages = [];
    const waiting = [];
    const settle = (value) => {
      resolve(value);
    };
    const deliver = (message) => {
      messages.push(message);
      waiting.splice(0).forEach((wake) => wake());
    };
    socket.on("connect", () => {
      const lines = [
        `GET ${path} HTTP/1.1`,
        `Host: 127.0.0.1:${port}`,
        "Upgrade: websocket",
        "Connection: Upgrade",
        `Sec-WebSocket-Key: ${randomBytes(16).toString("base64")}`,
        "Sec-WebSocket-Version: 13",
        ...(origin === undefined ? [] : [`Origin: ${origin}`]),
        ...Object.entries(headers).map(([name, value]) => `${name}: ${value}`),
      ];
      socket.write(lines.join("\r\n") + "\r\n\r\n");
    });
    let closed = false;
    socket.on("close", () => {
      closed = true;
      if (upgraded === null) settle({ status: Number(/HTTP\/1\.1 (\d+)/.exec(buffer.toString("latin1"))?.[1] ?? 0) });
      waiting.splice(0).forEach((wake) => wake());
    });
    socket.on("error", () => {});
    socket.on("data", (chunk) => {
      buffer = Buffer.concat([buffer, chunk]);
      if (upgraded === null) {
        const end = buffer.indexOf("\r\n\r\n");
        if (end < 0) return;
        const status = Number(/HTTP\/1\.1 (\d+)/.exec(buffer.subarray(0, end).toString("latin1"))?.[1] ?? 0);
        if (status !== 101) {
          upgraded = false;
          socket.destroy();
          return settle({ status });
        }
        buffer = buffer.subarray(end + 4);
        upgraded = true;
        settle({
          status,
          send: (json) => socket.write(frame(0x1, typeof json === "string" ? json : JSON.stringify(json))),
          sendBinary: (bytes) => socket.write(frame(0x2, bytes)),
          raw: (bytes) => socket.write(bytes),
          messages,
          closed: () => closed,
          next: (test, timeout = 5000) =>
            new Promise((done) => {
              const deadline = setTimeout(() => done(null), timeout);
              const look = () => {
                const found = messages.find(test);
                if (found !== undefined) {
                  clearTimeout(deadline);
                  return done(found);
                }
                if (closed) {
                  clearTimeout(deadline);
                  return done(null);
                }
                waiting.push(look);
              };
              look();
            }),
          close: () => socket.destroy(),
        });
      }
      for (;;) {
        if (buffer.length < 2) return;
        const opcode = buffer[0] & 0x0f;
        let length = buffer[1] & 0x7f;
        let at = 2;
        if (length === 126) {
          if (buffer.length < 4) return;
          length = buffer.readUInt16BE(2);
          at = 4;
        } else if (length === 127) {
          if (buffer.length < 10) return;
          length = Number(buffer.readBigUInt64BE(2));
          at = 10;
        }
        if (buffer.length < at + length) return;
        const payload = buffer.subarray(at, at + length);
        buffer = buffer.subarray(at + length);
        if (opcode === 0x1) {
          const text = payload.toString("utf8");
          try {
            deliver(JSON.parse(text));
          } catch {
            deliver({ text });
          }
        } else if (opcode === 0x2) deliver({ binary: Buffer.from(payload) });
        else if (opcode === 0x8) deliver({ close: true });
      }
    });
  });

export const http = ({ port, method = "GET", path, headers = {}, body = "" }) =>
  new Promise((resolve) => {
    const socket = connect(port, "127.0.0.1");
    let answer = Buffer.alloc(0);
    socket.on("connect", () => {
      const lines = [`${method} ${path} HTTP/1.1`, ...("Host" in headers ? [] : [`Host: 127.0.0.1:${port}`]), ...Object.entries(headers).map(([name, value]) => `${name}: ${value}`)];
      if (method === "POST" || method === "PATCH") lines.push(`Content-Length: ${Buffer.byteLength(body)}`);
      socket.write(lines.join("\r\n") + "\r\n\r\n" + body);
    });
    socket.on("data", (chunk) => (answer = Buffer.concat([answer, chunk])));
    socket.on("error", () => {});
    socket.on("close", () => {
      const text = answer.toString("utf8");
      const end = text.indexOf("\r\n\r\n");
      const head = end < 0 ? text : text.slice(0, end);
      resolve({
        status: Number(/HTTP\/1\.1 (\d+)/.exec(head)?.[1] ?? 0),
        headers: Object.fromEntries(head.split("\r\n").slice(1).map((line) => [line.slice(0, line.indexOf(":")).toLowerCase(), line.slice(line.indexOf(":") + 1).trim()])),
        body: end < 0 ? "" : text.slice(end + 4),
      });
    });
  });
