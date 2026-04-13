import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';
import { hashPassword, comparePassword } from '../utils/password.util';
import { generateToken } from '../utils/jwt.util';

// ============================================================================
// REGISTER
// ============================================================================
export const register = async (req: Request, res: Response) => {
  try {
    const { phoneNumber, password, handle, firstName, lastName, age, college } = req.body;

    console.log('Register request body:', req.body);
    // Validation
    if (!phoneNumber || !password || !handle || !firstName || !lastName || !age || !college) {
      console.log('Missing fields in registration bingo');
      return res.status(400).json({
        error: {
          message: 'All fields are required',
          code: 'MISSING_FIELDS',
        },
      });
    }

    // Validate age
    if (age < 18 || age > 120) {
      return res.status(400).json({
        error: {
          message: 'Age must be between 18 and 120',
          code: 'INVALID_AGE',
        },
      });
    }

    // Validate handle format (alphanumeric + underscores, 3-30 chars)
    const handleRegex = /^[a-zA-Z0-9_]{3,30}$/;
    if (!handleRegex.test(handle)) {
      return res.status(400).json({
        error: {
          message: 'Handle must be 3-30 characters and contain only letters, numbers, and underscores',
          code: 'INVALID_HANDLE',
        },
      });
    }

    // Check if phone number already exists
    const existingPhone = await prisma.user.findUnique({
      where: { phoneNumber },
    });

    if (existingPhone) {
      return res.status(400).json({
        error: {
          message: 'Phone number already registered',
          code: 'PHONE_EXISTS',
        },
      });
    }

    // Check if handle already exists (case-insensitive)
    const existingHandle = await prisma.user.findFirst({
      where: {
        handle: {
          equals: handle,
          mode: 'insensitive',
        },
      },
    });

    if (existingHandle) {
      return res.status(400).json({
        error: {
          message: 'Handle already taken',
          code: 'HANDLE_EXISTS',
        },
      });
    }

    // Hash password
    const passwordHash = await hashPassword(password);

    // Create user
    const user = await prisma.user.create({
      data: {
        phoneNumber,
        passwordHash,
        handle,
        firstName,
        lastName,
        age,
        college,
      },
      select: {
        id: true,
        phoneNumber: true,
        handle: true,
        firstName: true,
        lastName: true,
        age: true,
        college: true,
        industry: true,
        neighborhood: true,
        locationSharingEnabled: true,
        createdAt: true,
        updatedAt: true,
      },
    });

    // Generate JWT token
    const token = generateToken(user.id);

    return res.status(201).json({
      user,
      token,
    });
  } catch (error) {
    console.error('Register error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to register user',
        code: 'REGISTRATION_FAILED',
      },
    });
  }
};

// ============================================================================
// LOGIN
// ============================================================================
export const login = async (req: Request, res: Response) => {
  try {
    const { phoneNumber, password } = req.body;

    // Validation
    if (!phoneNumber || !password) {
      return res.status(400).json({
        error: {
          message: 'Phone number and password are required',
          code: 'MISSING_CREDENTIALS',
        },
      });
    }

    // Find user by phone number
    const user = await prisma.user.findUnique({
      where: { phoneNumber },
    });

    if (!user) {
      return res.status(401).json({
        error: {
          message: 'Invalid credentials',
          code: 'INVALID_CREDENTIALS',
        },
      });
    }

    // Verify password
    const isValidPassword = await comparePassword(password, user.passwordHash);

    if (!isValidPassword) {
      return res.status(401).json({
        error: {
          message: 'Invalid credentials',
          code: 'INVALID_CREDENTIALS',
        },
      });
    }

    // Generate JWT token
    const token = generateToken(user.id);

    // Return user data (exclude password hash)
    const { passwordHash, ...userWithoutPassword } = user;

    return res.status(200).json({
      user: userWithoutPassword,
      token,
    });
  } catch (error) {
    console.error('Login error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to login',
        code: 'LOGIN_FAILED',
      },
    });
  }
};
