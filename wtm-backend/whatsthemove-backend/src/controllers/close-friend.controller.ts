import { Request, Response } from 'express';
import prisma from '../utils/prisma.util';

// ============================================================================
// GET ALL CLOSE FRIENDS AND REQUESTS
// ============================================================================
export const getCloseFriends = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;

    // Get all close friendships involving this user
    const allCloseFriendships = await prisma.closeFriendship.findMany({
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

    // Separate into categories
    const closeFriends = [];
    const incomingRequests = [];
    const outgoingRequests = [];

    for (const closeFriendship of allCloseFriendships) {
      const otherUser = closeFriendship.requesterId === userId ? closeFriendship.addressee : closeFriendship.requester;
      const isRequester = closeFriendship.requesterId === userId;

      const userData = {
        id: otherUser.id,
        handle: otherUser.handle,
        displayName: `${otherUser.firstName} ${otherUser.lastName}`,
        age: otherUser.age,
        college: otherUser.college,
      };

      if (closeFriendship.status === 'accepted') {
        closeFriends.push({...userData,
          closeFriendshipId: closeFriendship.id,
        });
      } else {
        // Pending request
        if (isRequester) {
          outgoingRequests.push({
            ...userData,
            closeFriendshipId: closeFriendship.id,
            requestedAt: closeFriendship.createdAt,
          });
        } else {
          incomingRequests.push({
            ...userData,
            closeFriendshipId: closeFriendship.id,
            requestedAt: closeFriendship.createdAt,
          });
        }
      }
    }

    return res.json({
      closeFriends,
      incomingRequests,
      outgoingRequests,
    });
  } catch (error) {
    console.error('Get close friends error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to fetch close friends',
        code: 'FETCH_FAILED',
      },
    });
  }
};

// ============================================================================
// SEND CLOSE FRIEND REQUEST
// ============================================================================
export const sendCloseFriendRequest = async (req: Request, res: Response) => {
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

    // Check if they are already friends
    const friendship = await prisma.friendship.findFirst({
      where: {
        OR: [
          { requesterId: userId, addresseeId: targetUserId },
          { requesterId: targetUserId, addresseeId: userId },
        ],
        status: 'accepted',
      },
    });

    if (!friendship) {
      return res.status(400).json({
        error: {
          message: 'Must be friends before sending close friend request',
          code: 'NOT_FRIENDS',
        },
      });
    }

    // Check if close friendship already exists
    const existingCloseFriendship = await prisma.closeFriendship.findFirst({
      where: {
        OR: [
          { requesterId: userId, addresseeId: targetUserId },
          { requesterId: targetUserId, addresseeId: userId },
        ],
      },
    });

    if (existingCloseFriendship) {
      return res.status(400).json({
        error: {
          message:
            existingCloseFriendship.status === 'accepted'
              ? 'Already close friends'
              : 'Close friend request already exists',
          code: 'CLOSE_FRIENDSHIP_EXISTS',
        },
      });
    }

    // Create close friend request
    const closeFriendship = await prisma.closeFriendship.create({
      data: {
        requesterId: userId,
        addresseeId: targetUserId,
        status: 'pending',
      },
    });

    return res.status(201).json({
      message: 'Close friend request sent',
      closeFriendship: {
        id: closeFriendship.id,
        requesterId: closeFriendship.requesterId,
        addresseeId: closeFriendship.addresseeId,
        status: closeFriendship.status,
        createdAt: closeFriendship.createdAt,
      },
    });
  } catch (error) {
    console.error('Send close friend request error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to send close friend request',
        code: 'REQUEST_FAILED',
      },
    });
  }
};

// ============================================================================
// ACCEPT CLOSE FRIEND REQUEST
// ============================================================================
export const acceptCloseFriendRequest = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;
    const { closeFriendshipId } = req.params;

    const closeFriendship = await prisma.closeFriendship.findUnique({
      where: { id: closeFriendshipId },
    });

    if (!closeFriendship) {
      return res.status(404).json({
        error: {
          message: 'Close friendship not found',
          code: 'CLOSE_FRIENDSHIP_NOT_FOUND',
        },
      });
    }

    // Only the addressee can accept
    if (closeFriendship.addresseeId !== userId) {
      return res.status(403).json({
        error: {
          message: 'Not authorized to accept this request',
          code: 'NOT_AUTHORIZED',
        },
      });
    }

    if (closeFriendship.status === 'accepted') {
      return res.status(400).json({
        error: {
          message: 'Close friend request already accepted',
          code: 'ALREADY_ACCEPTED',
        },
      });
    }

    // Accept the request
    const updatedCloseFriendship = await prisma.closeFriendship.update({
      where: { id: closeFriendshipId },
      data: { status: 'accepted' },
    });

    return res.json({
      message: 'Close friend request accepted',
      closeFriendship: {
        id: updatedCloseFriendship.id,
        status: updatedCloseFriendship.status,
        updatedAt: updatedCloseFriendship.updatedAt,
      },
    });
  } catch (error) {
    console.error('Accept close friend request error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to accept close friend request',
        code: 'ACCEPT_FAILED',
      },
    });
  }
};

// ============================================================================
// DELETE CLOSE FRIENDSHIP (Decline/Cancel/Remove)
// ============================================================================
export const deleteCloseFriendship = async (req: Request, res: Response) => {
  try {
    const userId = req.userId!;
    const { closeFriendshipId } = req.params;

    const closeFriendship = await prisma.closeFriendship.findUnique({
      where: { id: closeFriendshipId },
    });

    if (!closeFriendship) {
      return res.status(404).json({
        error: {
          message: 'Close friendship not found',
          code: 'CLOSE_FRIENDSHIP_NOT_FOUND',
        },
      });
    }

    // Only people involved in the close friendship can delete it
    if (closeFriendship.requesterId !== userId && closeFriendship.addresseeId !== userId) {
      return res.status(403).json({
        error: {
          message: 'Not authorized to delete this close friendship',
          code: 'NOT_AUTHORIZED',
        },
      });
    }

    // Delete the close friendship
    await prisma.closeFriendship.delete({
      where: { id: closeFriendshipId },
    });

    return res.json({
      message: 'Close friendship removed',
    });
  } catch (error) {
    console.error('Delete close friendship error:', error);
    return res.status(500).json({
      error: {
        message: 'Failed to delete close friendship',
        code: 'DELETE_FAILED',
      },
    });
  }
};
