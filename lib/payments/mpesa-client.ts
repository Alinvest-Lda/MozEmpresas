import "server-only";

import { constants, createPublicKey, publicEncrypt } from "node:crypto";

const C2B_PATH = "/ipg/v1x/c2bPayment/singleStage/";
const STATUS_PATH = "/ipg/v1x/queryTransactionStatus/";
const DEFAULT_TIMEOUT_MS = 60_000;
const MPESA_ORIGIN = "*";

export type MpesaConfig = {
  apiKey: string;
  publicKey: string;
  baseUrl: string;
  origin: string;
  c2bPort: string;
  statusPort: string;
  serviceProviderCode: string;
  timeoutMs?: number;
  c2bPath: string;
  statusPath: string;
  environment: "sandbox" | "production";
};

export type MpesaC2BInput = {
  transactionReference: string;
  customerMsisdn: string;
  amount: string;
  thirdPartyReference: string;
  serviceProviderCode: string;
};

export type MpesaC2BResponse = {
  output_ThirdPartyReference?: string;
  output_TransactionID?: string;
  output_ConversationID?: string;
  output_ResponseCode?: string;
  output_ResponseDesc?: string;
};

export type MpesaStatusInput = {
  thirdPartyReference: string;
  queryReference: string;
  serviceProviderCode: string;
};

export type MpesaStatusResponse = {
  output_ConversationID?: string;
  output_TransactionID?: string;
  output_ResponseDesc?: string;
  output_ResponseCode?: string;
  output_ThirdPartyReference?: string;
  output_ResponseTransactionStatus?: "Cancelled" | "Completed" | "Expired" | "N/A" | string;
};

export class MpesaApiError extends Error {
  constructor(
    message: string,
    readonly httpStatus: number,
    readonly responseCode?: string,
    readonly responseDescription?: string,
  ) {
    super(message);
    this.name = "MpesaApiError";
  }
}

/**
 * The authenticated Vodacom portal's Java SDK encrypts the 32-character API
 * key with the X.509-encoded RSA public key and sends the Base64 ciphertext
 * as the Bearer credential. Java Cipher.getInstance("RSA") uses PKCS#1 v1.5
 * padding with the standard JCE provider.
 */
export function createMpesaBearerToken(apiKey: string, publicKeyBase64: string): string {
  if (!apiKey || !publicKeyBase64) {
    throw new Error("M-Pesa API credentials are not configured.");
  }
  if (apiKey.length !== 32) {
    throw new Error("M-Pesa API Key must contain exactly 32 characters.");
  }

  let der: Buffer;
  try {
    const normalized = publicKeyBase64.replace(/-----BEGIN PUBLIC KEY-----|-----END PUBLIC KEY-----|\s+/g, "");
    der = Buffer.from(normalized, "base64");
    if (der.length === 0) throw new Error("Empty public key.");
  } catch {
    throw new Error("M-Pesa public key is invalid.");
  }

  try {
    const key = createPublicKey({ key: der, format: "der", type: "spki" });
    if (key.asymmetricKeyType !== "rsa" || key.asymmetricKeyDetails?.modulusLength !== 4096) {
      throw new Error("Unexpected RSA public key.");
    }
    return publicEncrypt(
      { key, padding: constants.RSA_PKCS1_PADDING },
      Buffer.from(apiKey, "utf8"),
    ).toString("base64");
  } catch {
    throw new Error("Unable to generate M-Pesa authorization token.");
  }
}


function operationUrl(baseUrl: string, port: string, path: string): URL {
  const url = new URL(baseUrl);
  if (url.protocol !== "https:") throw new Error("M-Pesa API requires HTTPS in every environment.");
  if (!/^\d{1,5}$/.test(port) || Number(port) < 1 || Number(port) > 65535) {
    throw new Error("M-Pesa operation port is invalid.");
  }
  url.port = port;
  url.pathname = path;
  url.search = "";
  url.hash = "";
  return url;
}

async function send<T>(
  config: MpesaConfig,
  url: URL,
  method: "GET" | "POST",
  payload?: Record<string, string>,
): Promise<T> {
  const token = createMpesaBearerToken(config.apiKey, config.publicKey);
  const headers = new Headers({
    Authorization: `Bearer ${token}`,
    "Content-Type": "application/json",
    Origin: MPESA_ORIGIN,
    Accept: "application/json",
  });

  if (method === "GET" && payload) {
    for (const [key, value] of Object.entries(payload)) url.searchParams.set(key, value);
  }

  let response: Response;
  try {
    response = await fetch(url, {
      method,
      headers,
      ...(method === "POST" && payload ? { body: JSON.stringify(payload) } : {}),
      signal: AbortSignal.timeout(config.timeoutMs ?? DEFAULT_TIMEOUT_MS),
      cache: "no-store",
      // Never forward the bearer token to a redirect destination.
      redirect: "manual",
    });
  } catch (error) {
    // Do not log credentials, request bodies, or provider responses.
    throw new MpesaApiError(
      error instanceof Error && error.name === "TimeoutError"
        ? "M-Pesa request timed out; reconcile transaction status before retrying."
        : "M-Pesa service is temporarily unavailable.",
      0,
    );
  }

  const raw = await response.text();
  let parsed: Record<string, unknown> = {};
  try {
    const value: unknown = raw ? JSON.parse(raw) : {};
    if (value && typeof value === "object" && !Array.isArray(value)) {
      parsed = value as Record<string, unknown>;
    }
  } catch {
    throw new MpesaApiError("M-Pesa returned an invalid response.", response.status);
  }

  const responseCode = typeof parsed.output_ResponseCode === "string"
    ? parsed.output_ResponseCode
    : undefined;
  const responseDescription = typeof parsed.output_ResponseDesc === "string"
    ? parsed.output_ResponseDesc
    : undefined;

  if (!response.ok && !responseCode) {
    throw new MpesaApiError(
      responseDescription || "M-Pesa rejected the request.",
      response.status,
      responseCode,
      responseDescription,
    );
  }

  return parsed as T;
}

function validateC2BInput(input: MpesaC2BInput): Record<string, string> {
  const values = {
    input_TransactionReference: input.transactionReference.trim(),
    input_CustomerMSISDN: input.customerMsisdn.trim(),
    input_Amount: input.amount.trim(),
    input_ThirdPartyReference: input.thirdPartyReference.trim(),
    input_ServiceProviderCode: input.serviceProviderCode.trim(),
  };

  if (Object.values(values).some((value) => !value)) {
    throw new Error("All M-Pesa C2B parameters are required.");
  }
  if (!/^\d+(\.\d{1,2})?$/.test(values.input_Amount) || Number(values.input_Amount) <= 0) {
    throw new Error("M-Pesa amount must be a positive value with up to two decimals.");
  }
  if (!/^[A-Za-z0-9]{1,20}$/.test(values.input_TransactionReference)) {
    throw new Error("M-Pesa TransactionReference must be alphanumeric and contain at most 20 characters.");
  }
  if (!/^[A-Za-z0-9]{1,20}$/.test(values.input_ThirdPartyReference)) {
    throw new Error("M-Pesa ThirdPartyReference must be alphanumeric and contain at most 20 characters.");
  }
  if (!/^2588[45][0-9]{7}$/.test(values.input_CustomerMSISDN)) {
    throw new Error("M-Pesa MSISDN must be a Vodacom 84/85 number in 258XXXXXXXXX format.");
  }
  return values;
}

export function createMpesaClient(config: MpesaConfig) {
  let gateway: URL;
  try {
    gateway = new URL(config.baseUrl);
  } catch {
    throw new Error("M-Pesa gateway URL is invalid.");
  }
  if (gateway.username || gateway.password || gateway.search || gateway.hash) {
    throw new Error("M-Pesa gateway URL must not contain credentials, query parameters, or fragments.");
  }
  if (config.environment === "production") {
    if (gateway.protocol !== "https:" || gateway.hostname !== "api.vm.co.mz") {
      throw new Error("M-Pesa Production gateway host or protocol is not permitted.");
    }
  } else if (gateway.hostname !== "api.sandbox.vm.co.mz" || gateway.protocol !== "https:") {
    throw new Error("M-Pesa Sandbox gateway host is invalid.");
  }
  return {
    initiateC2B(input: MpesaC2BInput) {
      const url = operationUrl(config.baseUrl, config.c2bPort, config.c2bPath || C2B_PATH);
      return send<MpesaC2BResponse>(config, url, "POST", validateC2BInput(input));
    },

    queryTransactionStatus(input: MpesaStatusInput) {
      const values = {
        input_ThirdPartyReference: input.thirdPartyReference.trim(),
        input_QueryReference: input.queryReference.trim(),
        input_ServiceProviderCode: input.serviceProviderCode.trim(),
      };
      if (Object.values(values).some((value) => !value)) {
        throw new Error("All M-Pesa transaction-status parameters are required.");
      }
      const url = operationUrl(config.baseUrl, config.statusPort, config.statusPath || STATUS_PATH);
      return send<MpesaStatusResponse>(config, url, "GET", values);
    },
  };
}
