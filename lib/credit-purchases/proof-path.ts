const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const PROOF_FILE = /^([0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12})\.(jpg|png|webp|pdf)$/i;

/** Only allow the authenticated requester's own UUID-named proof object. */
export function isOwnedCreditProofPath(path: unknown, requesterUserId: unknown): path is string {
  if (typeof path !== "string" || typeof requesterUserId !== "string" || !UUID.test(requesterUserId)) {
    return false;
  }
  const parts = path.split("/");
  if (parts.length !== 2 || parts[0] !== requesterUserId) return false;
  return PROOF_FILE.test(parts[1]);
}
