const jwt = require('jsonwebtoken');
const User = require('../models/User');

const parseBoolean = (value) => value === true || value === 'true' || value === 1 || value === '1';

/**
 * JWT Authentication Middleware
 * Verifies the token and attaches user to request
 */
const authenticate = async (req, res, next) => {
  try {
    // Get token from header
    const authHeader = req.headers.authorization;
    
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return res.status(401).json({
        success: false,
        error: 'Access denied. No token provided.',
        code: 'NO_TOKEN'
      });
    }
    
    const token = authHeader.split(' ')[1];
    
    if (!token) {
      return res.status(401).json({
        success: false,
        error: 'Access denied. Invalid token format.',
        code: 'INVALID_FORMAT'
      });
    }
    
    // Verify token
    const decoded = jwt.verify(token, process.env.JWT_SECRET);
    
    // Find user
    const user = await User.findById(decoded.userId);
    
    if (!user) {
      return res.status(401).json({
        success: false,
        error: 'User not found.',
        code: 'USER_NOT_FOUND'
      });
    }
    
    if (!user.isActive) {
      return res.status(403).json({
        success: false,
        error: 'Account has been deactivated.',
        code: 'ACCOUNT_DEACTIVATED'
      });
    }
    
    // Attach user to request
    req.user = user;
    req.userId = user._id;
    
    next();
  } catch (error) {
    console.error('[Auth Middleware] Error:', error.message);
    
    if (error.name === 'TokenExpiredError') {
      return res.status(401).json({
        success: false,
        error: 'Token has expired.',
        code: 'TOKEN_EXPIRED'
      });
    }
    
    if (error.name === 'JsonWebTokenError') {
      return res.status(401).json({
        success: false,
        error: 'Invalid token.',
        code: 'INVALID_TOKEN'
      });
    }
    
    return res.status(500).json({
      success: false,
      error: 'Authentication failed.',
      code: 'AUTH_ERROR'
    });
  }
};

/**
 * Optional Authentication Middleware
 * Attaches user if token present, but doesn't require it
 */
const optionalAuth = async (req, res, next) => {
  try {
    const authHeader = req.headers.authorization;
    
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return next();
    }
    
    const token = authHeader.split(' ')[1];
    
    if (!token) {
      return next();
    }
    
    const decoded = jwt.verify(token, process.env.JWT_SECRET);
    const user = await User.findById(decoded.userId);
    
    if (user && user.isActive) {
      req.user = user;
      req.userId = user._id;
    }
    
    next();
  } catch (error) {
    // Silently continue without auth
    next();
  }
};

/**
 * Plan Requirement Middleware Factory
 * Creates middleware that requires specific plan level
 */
const requirePlan = (allowedPlans) => {
  return (req, res, next) => {
    if (!req.user) {
      return res.status(401).json({
        success: false,
        error: 'Authentication required.',
        code: 'AUTH_REQUIRED'
      });
    }
    
    const plans = Array.isArray(allowedPlans) ? allowedPlans : [allowedPlans];
    
    if (!plans.includes(req.user.plan)) {
      return res.status(403).json({
        success: false,
        error: `This feature requires one of the following plans: ${plans.join(', ')}`,
        code: 'PLAN_REQUIRED',
        currentPlan: req.user.plan,
        requiredPlans: plans
      });
    }
    
    next();
  };
};

/**
 * Usage Limit Check Middleware
 * Checks if user has remaining daily analyses
 */
const checkUsageLimit = async (req, res, next) => {
  try {
    if (!req.user) {
      return res.status(401).json({
        success: false,
        error: 'Authentication required.',
        code: 'AUTH_REQUIRED'
      });
    }
    
    // Reload user to get fresh usage data
    const user = await User.findById(req.user._id);
    const isShuffle = parseBoolean(req.body?.isShuffle) || parseBoolean(req.query?.isShuffle);

    user.resetDailyCountersIfNeeded();

    if (isShuffle) {
      const remainingShuffles = user.getRemainingShuffles();
      if (remainingShuffles <= 0) {
        return res.status(429).json({
          success: false,
          error: 'Shuffle limit reached for today.',
          code: 'SHUFFLE_LIMIT_REACHED',
          remainingShuffles,
          remainingAnalyses: user.getRemainingAnalyses()
        });
      }
      req.user = user;
      return next();
    }

    if (!user.canPerformAnalysis()) {
      const resetTime = new Date();
      resetTime.setUTCHours(24, 0, 0, 0); // Next midnight UTC
      
      return res.status(429).json({
        success: false,
        error: 'Daily analysis limit reached.',
        code: 'LIMIT_REACHED',
        plan: user.plan,
        dailyLimit: user.planLimits.dailyLimit,
        usedToday: user.dailyUsageCount,
        resetsAt: resetTime.toISOString(),
        upgradeMessage: user.plan === 'free' 
          ? 'Upgrade to Pro for 50 daily analyses!' 
          : user.plan === 'pro' 
            ? 'Upgrade to Ultra for unlimited analyses!' 
            : null
      });
    }
    
    // Update req.user with fresh data
    req.user = user;
    
    next();
  } catch (error) {
    console.error('[Usage Check] Error:', error);
    return res.status(500).json({
      success: false,
      error: 'Failed to check usage limit.',
      code: 'USAGE_CHECK_ERROR'
    });
  }
};

/**
 * Generate JWT token for user
 */
const generateToken = (user) => {
  return jwt.sign(
    {
      userId: user._id,
      email: user.email,
      plan: user.plan
    },
    process.env.JWT_SECRET,
    { expiresIn: process.env.JWT_EXPIRES_IN || '7d' }
  );
};

/**
 * Verify social login token (Apple/Google)
 */
const verifySocialToken = async (provider, token) => {
  // In production, verify tokens with respective providers
  // This is a placeholder for the verification logic
  
  if (provider === 'apple') {
    // Verify with Apple's public keys
    // https://appleid.apple.com/auth/keys
    console.log('[Auth] Verifying Apple token...');
    // TODO: Implement Apple token verification
    // For now, decode and trust (NOT for production)
  }
  
  if (provider === 'google') {
    // Verify with Google
    // https://www.googleapis.com/oauth2/v3/tokeninfo?id_token=
    console.log('[Auth] Verifying Google token...');
    // TODO: Implement Google token verification
  }
  
  return true;
};

module.exports = {
  authenticate,
  optionalAuth,
  requirePlan,
  checkUsageLimit,
  generateToken,
  verifySocialToken
};
