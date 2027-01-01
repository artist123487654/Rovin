const { parseResponse, mt, getMainLocale } = require("./response.cjs");
const http = require("node:http");
const { status } = require("./pairing.cjs");

// Resolve through tailscaled, never public DNS. Keep the stable node ID across reconnects.
async function resolve(input, expected) {
  const value = input
    .trim()
    .replace(/^http:\/\//i, "")
    .replace(/\/$/, "");
  const match = /^([a-z0-9.-]+)(?::([0-9]{1,5}))?$/i.exec(value);
  if (
    !match ||
    Number(match[2] ?? 8787) < 1 ||
    Number(match[2] ?? 8787) > 65535
  )
    throw Error(mt("directAddrInvalid"));
  const host = match[1].toLowerCase().replace(/\.$/, "");
  const net = await status("status").catch(() => null);
  const me = net?.Self;
  if (
    !me?.Online ||
    !me.UserID ||
    me.Tags?.length ||
    net.BackendState !== "Running"
  )
    throw Error(mt("tailscaleSignIn"));
  const found = Object.values(net.Peer || {}).filter(
    (p) =>
      p.ID &&
      p.UserID === me.UserID &&
      !p.Tags?.length &&
      !p.Expired &&
      (expected
        ? p.ID === expected
        : [
            p.HostName,
            p.DNSName,
            p.DNSName?.split(".")[0],
            ...p.TailscaleIPs,
          ].some((n) => n?.toLowerCase().replace(/\.$/, "") === host)),
  );
  if (found.length !== 1) throw Error(mt("directPeerNotUnique"));
  const ip = (p) =>
    p.TailscaleIPs.find((x) =>
      /^100\.(6[4-9]|[78]\d|9\d|1[01]\d|12[0-7])\.\d+\.\d+$/.test(x),
    );
  const localAddress = ip(me),
    remote = ip(found[0]);
  if (!localAddress || !remote) throw Error(mt("directNoIpv4"));
  return {
    localAddress,
    remote,
    node: found[0].ID,
    port: Number(match[2] ?? 8787),
  };
}
async function directRequest(target, route, data, timeout) {
  const { localAddress, remote, port } = await resolve(target.url, target.node);
  return new Promise((ok, fail) => {
    const body =
      data === undefined ? undefined : Buffer.from(JSON.stringify(data));
    const req = http.request(
      {
        host: remote,
        port,
        localAddress,
        agent: false,
        path: "/v1/" + route,
        method: body ? "POST" : "GET",
        signal: AbortSignal.timeout(timeout),
        headers: {
          "X-Rovin-Direct": "1",
          "Accept-Language": getMainLocale(),
          ...(body
            ? {
                "Content-Type": "application/json",
                "Content-Length": body.length,
              }
            : {}),
        },
      },
      (res) => {
        let text = "";
        res.setEncoding("utf8");
        res.on("error", fail);
        res.on("data", (chunk) => {
          text += chunk;
        });
        res.on("end", () => {
          try {
            ok(parseResponse(route, res.statusCode, text));
          } catch (e) {
            fail(e);
          }
        });
      },
    );
    req.on("error", () => fail(Error(mt("directConnectFailed"))));
    req.end(body);
  });
}
module.exports = { resolve, directRequest };
