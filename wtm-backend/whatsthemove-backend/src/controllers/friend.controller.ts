import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';
import { invalidateFriendTiers } from '../services/friend-tier-cache';

// ============================================================================
// GET ALL FRIENDS AND REQUESTS
// ============================================================================
export const getFriends = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;

    // Get all friendships involving this user
    const allFriendships = await prisma.friendship.findMany({
      where: {
        OR: [{ requesterId: userId }, { addresseeId: userId }],
      },
      include: {
        requester: {
          select: {
            id: true,
            handle: true,
            firstName: true,
            lastName: true,
            age: true,
            college: true,
          },
        },
        addressee: {
          select: {
            id: true,
            handle: true,
            firstName: true,
            lastName: true,
            age: true,
            college: true,
          },
        },
      },
    });

    // Batch-fetch all close friendships to avoid N+1 queries
    const allCloseFriendships = await prisma.closeFriendship.findMany({
      where: { OR: [{ requesterId: userId }, { addresseeId: userId }] },
    });
    const closeFriendshipByPeer = new Map<string, typeof allCloseFriendships[0]>();
    for (const cf of allCloseFriendships) {
      const peer = cf.requesterId === userId ? cf.addresseeId : cf.requesterId;
      closeFriendshipByPeer.set(peer, cf);
    }

    // Separate into categories
    const friends = [];
    const incomingRequests = [];
    const outgoingRequests = [];

    for (const friendship of allFriendships) {
      const otherUser = friendship.requesterId === userId ? friendship.addressee : friendship.requester;
      const isRequester = friendship.requesterId === userId;

      const userData = {
        id: otherUser.id,
        handle: otherUser.handle,
        displayName: `${otherUser.firstName} ${otherUser.lastName}`,
        age: otherUser.age,
        college: otherUser.college,
      };

      if (friendship.status === 'accepted') {
        const closeFriendship = closeFriendshipByPeer.get(otherUser.id);

        let closeFriendStatus = 'none';
        if (closeFriendship) {
          if (closeFriendship.status === 'pending') {
            closeFriendStatus = closeFriendship.requesterId === userId ? 'pending_outgoing' : 'pending_incoming';
          } else {
            closeFriendStatus = 'close_friends';
          }
        }

        friends.push({
          ...userData,
          friendshipId: friendship.id,
          friendshipStatus: 'friends',
          closeFriendStatus,
        });
      } else {
        // Pending request
        if (isRequester) {
          outgoingRequests.push({
            ...userData,
            friendshipId: friendship.id,
            requestedAt: friendship.createdAt,
          });
        } else {
          incomingRequests.push({
            ...userData,
            friendshipId: friendship.id,
            requestedAt: friendship.createdAt,
          });
        }
      }
    }

    return res.json({
      friends,
      incomingRequests,
      outgoingRequests,
    });
  } catch (error) {
    console.error('Get friends error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to fetch friends',
        code: 'FETCH_FAILED',
      },
    });
  }
};

// ============================================================================
// SEND FRIEND REQUEST
// ============================================================================
export const sendFriendRequest = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;
    const { userId: targetUserId } = req.body;

    // Validation
    if (!targetUserId) {
      return res.status(400).json({
        error: {
          message: 'Target user ID is required',
          code: 'MISSING_USER_ID',
        },
      });
    }

    if (userId === targetUserId) {
      return res.status(400).json({
        error: {
          message: 'Cannot send friend request to yourself',
          code: 'SELF_REQUEST',
        },
      });
    }

    // Check if target user exists
    const targetUser = await prisma.user.findUnique({
      where: { id: targetUserId },
    });

    if (!targetUser) {
      return res.status(404).json({
        error: {
          message: 'User not found',
          code: 'USER_NOT_FOUND',
        },
      });
    }

    // Check if friendship already exists
    const existingFriendship = await prisma.friendship.findFirst({
      where: {
        OR: [
          { requesterId: userId, addresseeId: targetUserId },
          { requesterId: targetUserId, addresseeId: userId },
        ],
      },
    });

    if (existingFriendship) {
      return res.status(400).json({
        error: {
          message: existingFriendship.status === 'accepted' ? 'Already friends' : 'Friend request already exists',
          code: 'FRIENDSHIP_EXISTS',
        },
      });
    }

    // Create friend request
    const friendship = await prisma.friendship.create({
      data: {
        requesterId: userId,
        addresseeId: targetUserId,
        status: 'pending',
      },
    });

    return res.status(201).json({
      message: 'Friend request sent',
      friendship: {
        id: friendship.id,
        requesterId: friendship.requesterId,
        addresseeId: friendship.addresseeId,
        status: friendship.status,
        createdAt: friendship.createdAt,
      },
    });
  } catch (error) {
    console.error('Send friend request error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to send friend request',
        code: 'REQUEST_FAILED',
      },
    });
  }
};

// ============================================================================
// ACCEPT FRIEND REQUEST
// ============================================================================
export const acceptFriendRequest = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;
    const { friendshipId } = req.params;

    const friendship = await prisma.friendship.findUnique({
      where: { id: friendshipId },
    });

    if (!friendship) {
      return res.status(404).json({
        error: {
          message: 'Friendship not found',
          code: 'FRIENDSHIP_NOT_FOUND',
        },
      });
    }

    // Only the addressee can accept
    if (friendship.addresseeId !== userId) {
      return res.status(403).json({
        error: {
          message: 'Not authorized to accept this request',
          code: 'NOT_AUTHORIZED',
        },
      });
    }

    if (friendship.status === 'accepted') {
      return res.status(400).json({
        error: {
          message: 'Friend request already accepted',
          code: 'ALREADY_ACCEPTED',
        },
      });
    }

    // Accept the request
    const updatedFriendship = await prisma.friendship.update({
      where: { id: friendshipId },
      data: { status: 'accepted' },
    });

    // New edge — both users' tier sets are now stale.
    invalidateFriendTiers(friendship.requesterId);
    invalidateFriendTiers(friendship.addresseeId);

    return res.json({
      message: 'Friend request accepted',
      friendship: {
        id: updatedFriendship.id,
        status: updatedFriendship.status,
        updatedAt: updatedFriendship.updatedAt,
      },
    });
  } catch (error) {
    console.error('Accept friend request error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to accept friend request',
        code: 'ACCEPT_FAILED',
      },
    });
  }
};

// ============================================================================
// DELETE FRIENDSHIP (Decline/Cancel/Remove)
// ============================================================================
export const deleteFriendship = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;
    const { friendshipId } = req.params;

    const friendship = await prisma.friendship.findUnique({
      where: { id: friendshipId },
    });

    if (!friendship) {
      return res.status(404).json({
        error: {
          message: 'Friendship not found',
          code: 'FRIENDSHIP_NOT_FOUND',
        },
      });
    }

    // Only people involved in the friendship can delete it
    if (friendship.requesterId !== userId && friendship.addresseeId !== userId) {
      return res.status(403).json({
        error: {
          message: 'Not authorized to delete this friendship',
          code: 'NOT_AUTHORIZED',
        },
      });
    }

    // If removing an accepted friendship, also remove close friendship if it exists
    if (friendship.status === 'accepted') {
      const otherUserId = friendship.requesterId === userId ? friendship.addresseeId : friendship.requesterId;

      await prisma.closeFriendship.deleteMany({
        where: {
          OR: [
            { requesterId: userId, addresseeId: otherUserId },
            { requesterId: otherUserId, addresseeId: userId },
          ],
        },
      });
    }

    // Delete the friendship
    await prisma.friendship.delete({
      where: { id: friendshipId },
    });

    // Edge removed — invalidate both sides. (Pending requests don't affect
    // the graph but invalidating an empty-cache entry is a no-op anyway.)
    invalidateFriendTiers(friendship.requesterId);
    invalidateFriendTiers(friendship.addresseeId);

    return res.json({
      message: 'Friendship removed',
    });
  } catch (error) {
    console.error('Delete friendship error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to delete friendship',
        code: 'DELETE_FAILED',
      },
    });
  }
};
