import { assertEquals } from "jsr:@std/assert@1";

const REQUEST_ID = "11111111-1111-4111-8111-111111111111";
const OWNER_ID = "20000000-0000-4000-8000-000000000001";
const ADMIN_ID = "20000000-0000-4000-8000-000000000002";
// Signed-in with the password only, and after completing the second step.
const sessionToken = (aal: string) => `header.${btoa(JSON.stringify({ aal }))}.signature`;
const PASSWORD_ONLY = sessionToken("aal1");
const COMPLETED = sessionToken("aal2");
const ORDINARY_ID = "20000000-0000-4000-8000-000000000003";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

function noRows(): Response {
  return json([]);
}

function startServer(handler: (request: Request) => Response | Promise<Response>) {
  const server = Deno.serve({ hostname: "127.0.0.1", port: 0 }, handler);
  const port = (server.addr as Deno.NetAddr).port;
  return { server, url: `http://127.0.0.1:${port}` };
}

Deno.test("authenticated Edge Function HTTP handlers enforce user and business roles without sending M-Pesa requests", async () => {
  const config = {
    environment: "sandbox",
    sandbox_test_enabled: true,
    api_base_url: "https://api.sandbox.vm.co.mz",
    api_key: "12345678901234567890123456789012",
    public_key: "Zm9v",
    origin: "https://mozempresas.example",
    c2b_port: "18352",
    status_port: "18352",
    service_provider_code: "171717",
    sandbox_test_msisdn: "258841234567",
    sandbox_test_amount: "1",
    c2b_path: "/ipg/v1x/c2bPayment/singleStage/",
    status_path: "/ipg/v1x/queryTransactionStatus/",
    timeout_ms: 3000,
  };

  const requestRow = {
    id: REQUEST_ID,
    business_id: "30000000-0000-4000-8000-000000000001",
    requester_user_id: OWNER_ID,
    status: "PAID",
    payment_method: "MPESA",
    payment_reference: "METEST-REFERENCE",
    amount_mzn: 100,
    provider_transaction_id: "PROVIDER-TXN-1",
    mpesa_msisdn: "258841234567",
    mpesa_service_provider_code: "171717",
    mpesa_conversation_id: "CONVERSATION-1",
    mpesa_attempt_state: "ACCEPTED",
  };

  const backend = startServer(async (request) => {
    const url = new URL(request.url);
    const bearer = request.headers.get("authorization") ?? "";

    if (url.pathname === "/auth/v1/user") {
      const token = bearer.replace(/^Bearer\s+/i, "");
      const users: Record<string, { id: string; email: string }> = {
        "admin-token": { id: ADMIN_ID, email: "admin@example.test" },
        "owner-token": { id: OWNER_ID, email: "owner@example.test" },
        "ordinary-token": { id: ORDINARY_ID, email: "ordinary@example.test" },
      };
      if (token === PASSWORD_ONLY || token === COMPLETED) return json({ ...users["admin-token"], aud: "authenticated", role: "authenticated", app_metadata: {}, user_metadata: {}, factors: [{ id: "f", factor_type: "totp", status: "verified" }] });
      const user = users[token];
      return user
        ? json({ ...user, aud: "authenticated", role: "authenticated", app_metadata: {}, user_metadata: {} })
        : json({ message: "Invalid token" }, 401);
    }

    if (url.pathname === "/rest/v1/platform_members") {
      return url.searchParams.get("user_id") === `eq.${ADMIN_ID}`
        ? json({ user_id: ADMIN_ID })
        : noRows();
    }

    if (url.pathname === "/rest/v1/rpc/get_mpesa_gateway_runtime_config") {
      return json(config);
    }

    if (url.pathname === "/rest/v1/mpesa_sandbox_test_runs") {
      return noRows();
    }

    if (url.pathname === "/rest/v1/credit_purchase_requests") {
      return json(requestRow);
    }

    if (url.pathname === "/rest/v1/businesses") {
      return json({ id: requestRow.business_id, owner_id: OWNER_ID });
    }

    if (url.pathname === "/rest/v1/business_members") {
      return noRows();
    }

    if (url.pathname === "/rest/v1/rpc/mark_mpesa_gateway_callback_reconciled") {
      return json({ reconciled: true });
    }

    return json({ message: `Unexpected mock endpoint: ${request.method} ${url.pathname}` }, 404);
  });

  Deno.env.set("SUPABASE_URL", backend.url);
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "service-role-test-key");
  Deno.env.set("SUPABASE_ANON_KEY", "anon-test-key");
  Deno.env.set("MOZEMPRESAS_EDGE_HANDLER_TEST", "1");

  try {
    const { handler: sandboxHandler } = await import("../mpesa-sandbox-test/index.ts");
    const sandbox = startServer(sandboxHandler);
    try {
      const missingAuth = await fetch(sandbox.url, { method: "GET" });
      assertEquals(missingAuth.status, 401);
      await missingAuth.body?.cancel();

      const nonAdmin = await fetch(sandbox.url, {
        method: "GET",
        headers: { authorization: "Bearer ordinary-token" },
      });
      assertEquals(nonAdmin.status, 401);
      await nonAdmin.body?.cancel();

      const authorizedAdmin = await fetch(sandbox.url, {
        method: "GET",
        headers: { authorization: "Bearer admin-token" },
      });
      const adminBody = await authorizedAdmin.text();
      assertEquals(authorizedAdmin.status, 404);
      assertEquals(JSON.parse(adminBody).error, "No Sandbox test request exists yet.");

      for (const [token, status] of [[PASSWORD_ONLY, 401], [COMPLETED, 404]] as const) {
        const response = await fetch(sandbox.url, { method: "GET", headers: { authorization: `Bearer ${token}` } });
        assertEquals(response.status, status);
        await response.body?.cancel();
      }
    } finally {
      await sandbox.server.shutdown();
    }

    const { handler: creditHandler } = await import("../mpesa-credit-purchase/index.ts");
    const credit = startServer(creditHandler);
    try {
      const passwordOnly = await fetch(credit.url, {
        method: "POST",
        headers: { authorization: `Bearer ${PASSWORD_ONLY}`, "content-type": "application/json" },
        body: JSON.stringify({ action: "status", requestId: REQUEST_ID }),
      });
      assertEquals(passwordOnly.status, 401);
      await passwordOnly.body?.cancel();

      const payload = JSON.stringify({ action: "status", request_id: REQUEST_ID });
      const forbidden = await fetch(credit.url, {
        method: "POST",
        headers: { authorization: "Bearer ordinary-token", "content-type": "application/json" },
        body: payload,
      });
      assertEquals(forbidden.status, 403);
      assertEquals((await forbidden.json()).error, "FORBIDDEN");

      const authorizedOwner = await fetch(credit.url, {
        method: "POST",
        headers: { authorization: "Bearer owner-token", "content-type": "application/json" },
        body: payload,
      });
      assertEquals(authorizedOwner.status, 200);
      assertEquals((await authorizedOwner.json()).result, "already_settled");

      const missingAuth = await fetch(credit.url, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: payload,
      });
      assertEquals(missingAuth.status, 401);
      await missingAuth.body?.cancel();
    } finally {
      await credit.server.shutdown();
    }
  } finally {
    await backend.server.shutdown();
  }
});
