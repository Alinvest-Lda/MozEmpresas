export type MpesaGatewayState = {
  environment: "sandbox" | "production";
  testEnabled: boolean;
  testMsisdn: string;
};

export type MpesaAvailability = { services: boolean; credits: boolean; testMode: boolean };

/**
 * Sandbox moves no money, so a Sandbox approval must never pay for a real
 * service or credit. While Sandbox is configured only the authorised test
 * number can be used, and only when the test switch is on.
 */
export function mpesaAvailability(state: MpesaGatewayState | null): MpesaAvailability {
  if (!state) return { services: false, credits: false, testMode: false };
  if (state.environment === "production") return { services: true, credits: false, testMode: false };
  const ready = state.testEnabled && state.testMsisdn !== "";
  return { services: ready, credits: ready, testMode: ready };
}

export function mpesaNumberAllowed(state: MpesaGatewayState, msisdn: string): boolean {
  return state.environment === "production" || (state.testEnabled && state.testMsisdn !== "" && state.testMsisdn === msisdn);
}

export const MPESA_UNAVAILABLE_MESSAGE = "O pagamento por M-Pesa não está disponível de momento. Escolha outra forma de pagamento.";
export const MPESA_TEST_NUMBER_MESSAGE = "O M-Pesa está em modo de teste e só aceita o número de teste autorizado. Escolha outra forma de pagamento.";
