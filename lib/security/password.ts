/** Shared password policy for newly created or changed credentials. */
export const PASSWORD_MIN_LENGTH = 8;
export const PASSWORD_MAX_LENGTH = 128;
export const PASSWORD_PATTERN = /^(?=.*[a-z])(?=.*[A-Z])(?=.*\\d)(?=.*[^A-Za-z0-9\\s]).{8,128}$/;

export function isStrongPassword(value: unknown): value is string {
  return typeof value === "string" && PASSWORD_PATTERN.test(value);
}

export const PASSWORD_POLICY_MESSAGE = "A password deve ter entre 8 e 128 caracteres e incluir maiúsculas, minúsculas, números e pelo menos um carácter especial.";
