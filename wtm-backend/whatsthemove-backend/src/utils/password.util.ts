import bcrypt from 'bcrypt';
import { randomBytes } from 'crypto';

const SALT_ROUNDS = 10;

export const hashPassword = async (password: string): Promise<string> => {
  return bcrypt.hash(password, SALT_ROUNDS);
};

export const comparePassword = async (password: string, hash: string): Promise<boolean> => {
  return bcrypt.compare(password, hash);
};

// A real hash of a random secret at the same cost, made once at startup in the
// background. Comparing against it makes "no such account" take as long as
// "wrong password", so login timing doesn't reveal which numbers have accounts.
const dummyHash = hashPassword(randomBytes(18).toString('base64'));

export const comparePasswordWithoutAccount = async (password: string): Promise<false> => {
  await bcrypt.compare(password, await dummyHash);
  return false;
};
