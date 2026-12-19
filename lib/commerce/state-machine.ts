export const commerceOrderTransitions: Record<string, readonly string[]> = {
  INTERESTED: ["CONTACTED", "CANCELLED"],
  CONTACTED: ["NEGOTIATING", "CANCELLED"],
  NEGOTIATING: ["AGREED", "CANCELLED"],
  AGREED: ["COMPLETED", "CANCELLED"],
};

export function canTransitionCommerceOrder(from: string, to: string): boolean {
  return commerceOrderTransitions[from]?.includes(to) ?? false;
}

export function isCommerceOrderStatus(value: string): boolean {
  return value === "INTERESTED" || value === "CONTACTED" || value === "NEGOTIATING" ||
    value === "AGREED" || value === "COMPLETED" || value === "CANCELLED";
}

export const listingTransitions: Record<string, readonly string[]> = {
  DRAFT: ["PUBLISHED", "ARCHIVED"],
  PUBLISHED: ["PAUSED", "SOLD_OUT", "ARCHIVED"],
  PAUSED: ["PUBLISHED", "SOLD_OUT", "ARCHIVED"],
  SOLD_OUT: ["PUBLISHED", "ARCHIVED"],
  ARCHIVED: [],
};

export function canTransitionListing(from: string, to: string): boolean {
  return listingTransitions[from]?.includes(to) ?? false;
}

export const commercePaymentTransitions: Record<string, readonly string[]> = {
  NOT_REQUIRED: ["PENDING", "PAID"],
  PENDING: ["PROOF_SUBMITTED", "PAID", "FAILED", "NOT_REQUIRED"],
  PROOF_SUBMITTED: ["PENDING", "PAID", "FAILED"],
  FAILED: ["PENDING", "NOT_REQUIRED"],
  PAID: ["REFUNDED"],
  REFUNDED: [],
};

export const commerceFulfillmentTransitions: Record<string, readonly string[]> = {
  NOT_STARTED: ["IN_PROGRESS", "CANCELLED"],
  IN_PROGRESS: ["DELIVERED", "COMPLETED", "CANCELLED"],
  DELIVERED: ["COMPLETED"],
  COMPLETED: [],
  CANCELLED: [],
};

export function canTransitionCommercePayment(from: string, to: string): boolean {
  return from === to || (commercePaymentTransitions[from]?.includes(to) ?? false);
}

export function canTransitionCommerceFulfillment(from: string, to: string): boolean {
  return from === to || (commerceFulfillmentTransitions[from]?.includes(to) ?? false);
}

export function getCommercePaymentTransitions(status: string): string[] {
  return [status, ...(commercePaymentTransitions[status] ?? [])];
}

export function getCommerceFulfillmentTransitions(status: string): string[] {
  return [status, ...(commerceFulfillmentTransitions[status] ?? [])];
}
