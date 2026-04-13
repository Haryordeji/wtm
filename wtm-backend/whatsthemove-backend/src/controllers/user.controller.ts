import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';
import { isValidIndustry, isValidNeighborhood } from '../constants/demographics';

// ============================================================================
// GET CURRENT USER PROFILE
// ============================================================================
export const getCurrentUser = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;

    const user = await prisma.user.findUnique({
      where: { id: userId },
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

    if (!user) {
      return res.status(404).json({
        error: {
          message: 'User not found',
          code: 'USER_NOT_FOUND',
        },
      });
    }

    return res.json(user);
  } catch (error) {
    console.error('Get current user error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to fetch user profile',
        code: 'FETCH_FAILED',
      },
    });
  }
};

// ============================================================================
// UPDATE CURRENT USER PROFILE
// ============================================================================
export const updateCurrentUser = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;
    const { firstName, lastName, age, college, handle, industry, neighborhood, locationSharingEnabled } = req.body;

    // Build update data object with only provided fields
    const updateData: any = {};
    if (firstName !== undefined) updateData.firstName = firstName;
    if (lastName !== undefined) updateData.lastName = lastName;
    if (age !== undefined) {
      if (age < 18 || age > 120) {
        return res.status(400).json({
          error: {
            message: 'Age must be between 18 and 120',
            code: 'INVALID_AGE',
          },
        });
      }
      updateData.age = age;
    }
    if (college !== undefined) updateData.college = college;
    if (industry !== undefined) {
      if (industry !== null && !isValidIndustry(industry)) {
        return res.status(400).json({
          error: {
            message: 'Invalid industry',
            code: 'INVALID_INDUSTRY',
          },
        });
      }
      updateData.industry = industry;
    }
    if (neighborhood !== undefined) {
      if (neighborhood !== null && !isValidNeighborhood(neighborhood)) {
        return res.status(400).json({
          error: {
            message: 'Invalid neighborhood',
            code: 'INVALID_NEIGHBORHOOD',
          },
        });
      }
      updateData.neighborhood = neighborhood;
    }
    if (handle !== undefined) {
      // Validate handle format
      const handleRegex = /^[a-zA-Z0-9_]{3,30}$/;
      if (!handleRegex.test(handle)) {
        return res.status(400).json({
          error: {
            message: 'Handle must be 3-30 characters and contain only letters, numbers, and underscores',
            code: 'INVALID_HANDLE',
          },
        });
      }

      // Check if handle is taken by another user
      const existingHandle = await prisma.user.findFirst({
        where: {
          handle: {
            equals: handle,
            mode: 'insensitive',
          },
          id: {
            not: userId,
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

      updateData.handle = handle;
    }
    if (locationSharingEnabled !== undefined) {
      if (typeof locationSharingEnabled !== 'boolean') {
        return res.status(400).json({
          error: {
            message: 'locationSharingEnabled must be a boolean',
            code: 'INVALID_LOCATION_SHARING',
          },
        });
      }
      updateData.locationSharingEnabled = locationSharingEnabled;
    }

    const user = await prisma.user.update({
      where: { id: userId },
      data: updateData,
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

    // Close Friends Map: toggling sharing OFF cleans up the roaming
    // UserLocation row so we don't leave stale coords at rest. `deleteMany`
    // is idempotent — a no-op if the row doesn't exist, which covers users
    // who never had sharing on in the first place. Presence (venue
    // check-ins) is deliberately NOT touched here; it's a separate concept.
    if (locationSharingEnabled === false) {
      await prisma.userLocation.deleteMany({ where: { userId } });
    }

    return res.json(user);
  } catch (error) {
    console.error('Update user error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to update profile',
        code: 'UPDATE_FAILED',
      },
    });
  }
};

// ============================================================================
// SEARCH USERS
// ============================================================================
export const searchUsers = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;
    const query = req.query.q as string;

    if (!query || query.length < 2) {
      return res.status(400).json({
        error: {
          message: 'Search query must be at least 2 characters',
          code: 'INVALID_QUERY',
        },
      });
    }

    // Search by handle, first name, or last name
    const users = await prisma.user.findMany({
      where: {
        AND: [
          {
            id: {
              not: userId, // Exclude current user from results
            },
          },
          {
            OR: [
              {
                handle: {
                  contains: query,
                  mode: 'insensitive',
                },
              },
              {
                firstName: {
                  contains: query,
                  mode: 'insensitive',
                },
              },
              {
                lastName: {
                  contains: query,
                  mode: 'insensitive',
                },
              },
            ],
          },
        ],
      },
      select: {
        id: true,
        handle: true,
        firstName: true,
        lastName: true,
        age: true,
        college: true,
      },
      take: 20, // Limit results
    });

    // For each user, compute friendship status relative to current user
    const usersWithStatus = await Promise.all(
      users.map(async (user) => {
        // Check friendship status
        const friendship = await prisma.friendship.findFirst({
          where: {
            OR: [
              { requesterId: userId, addresseeId: user.id },
              { requesterId: user.id, addresseeId: userId },
            ],
          },
        });

        let friendshipStatus: string;
        if (!friendship) {
          friendshipStatus = 'none';
        } else if (friendship.status === 'pending') {
          friendshipStatus = friendship.requesterId === userId ? 'pending_outgoing' : 'pending_incoming';
        } else {
          friendshipStatus = 'friends';
        }

        // Check close friend status (only if friends)
        let closeFriendStatus = 'none';
        if (friendshipStatus === 'friends') {
          const closeFriendship = await prisma.closeFriendship.findFirst({
            where: {
              OR: [
                { requesterId: userId, addresseeId: user.id },
                { requesterId: user.id, addresseeId: userId },
              ],
            },
          });

          if (closeFriendship) {
            if (closeFriendship.status === 'pending') {
              closeFriendStatus = closeFriendship.requesterId === userId ? 'pending_outgoing' : 'pending_incoming';
            } else {
              closeFriendStatus = 'close_friends';
            }
          }
        }

        return {
          id: user.id,
          handle: user.handle,
          displayName: `${user.firstName} ${user.lastName}`,
          age: user.age,
          college: user.college,
          friendshipStatus,
          closeFriendStatus,
        };
      })
    );

    return res.json({ users: usersWithStatus });
  } catch (error) {
    console.error('Search users error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to search users',
        code: 'SEARCH_FAILED',
      },
    });
  }
};

// ============================================================================
// GET USER BY ID
// ============================================================================
export const getUserById = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;
    const targetUserId = req.params.userId;

    const user = await prisma.user.findUnique({
      where: { id: targetUserId },
      select: {
        id: true,
        handle: true,
        firstName: true,
        lastName: true,
        age: true,
        college: true,
        industry: true,
        neighborhood: true,
      },
    });

    if (!user) {
      return res.status(404).json({
        error: {
          message: 'User not found',
          code: 'USER_NOT_FOUND',
        },
      });
    }

    // Check friendship status
    const friendship = await prisma.friendship.findFirst({
      where: {
        OR: [
          { requesterId: userId, addresseeId: targetUserId },
          { requesterId: targetUserId, addresseeId: userId },
        ],
      },
    });

    let friendshipStatus: string;
    if (!friendship) {
      friendshipStatus = 'none';
    } else if (friendship.status === 'pending') {
      friendshipStatus = friendship.requesterId === userId ? 'pending_outgoing' : 'pending_incoming';
    } else {
      friendshipStatus = 'friends';
    }

    // Check close friend status
    let closeFriendStatus = 'none';
    if (friendshipStatus === 'friends') {
      const closeFriendship = await prisma.closeFriendship.findFirst({
        where: {
          OR: [
            { requesterId: userId, addresseeId: targetUserId },
            { requesterId: targetUserId, addresseeId: userId },
          ],
        },
      });

      if (closeFriendship) {
        if (closeFriendship.status === 'pending') {
          closeFriendStatus = closeFriendship.requesterId === userId ? 'pending_outgoing' : 'pending_incoming';
        } else {
          closeFriendStatus = 'close_friends';
        }
      }
    }

    return res.json({
      id: user.id,
      handle: user.handle,
      displayName: `${user.firstName} ${user.lastName}`,
      age: user.age,
      college: user.college,
      industry: user.industry,
      neighborhood: user.neighborhood,
      friendshipStatus,
      closeFriendStatus,
    });
  } catch (error) {
    console.error('Get user by ID error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to fetch user',
        code: 'FETCH_FAILED',
      },
    });
  }
};
