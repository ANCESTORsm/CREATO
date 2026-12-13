const express = require('express');
const Stripe = require('stripe');
const User = require('../models/User');
const { authenticate } = require('../middleware/auth');

const router = express.Router();

// Initialize Stripe
const stripe = new Stripe(process.env.STRIPE_SECRET_KEY, { apiVersion: '2024-06-20' });

// ============================================
// PRICE CONFIGURATION
// ============================================
const PRICES = {
  pro: {
    monthly: process.env.STRIPE_PRICE_PRO_MONTHLY,
    yearly: process.env.STRIPE_PRICE_PRO_YEARLY
  },
  ultra: {
    monthly: process.env.STRIPE_PRICE_ULTRA_MONTHLY,
    yearly: process.env.STRIPE_PRICE_ULTRA_YEARLY
  }
};

// Validate that env contains Stripe Price IDs (must start with price_)
const assertPriceId = (value, label) => {
  if (!value) return false;
  const ok = /^price_[A-Za-z0-9]+$/.test(String(value));
  if (!ok) {
    console.error(`[Stripe] ❌ Invalid Price ID for ${label}: "${value}" (must start with price_)`);
  }
  return ok;
};


/**
 * @route   GET /api/subscription/plans
 * @desc    Get available subscription plans
 * @access  Public
 */
router.get('/plans', async (req, res) => {
  try {
    res.json({
      success: true,
      data: {
        plans: [
          {
            id: 'free',
            name: 'Free',
            price: 0,
            features: [
              'Up to 10 photos per analysis',
              '3 analyses per day',
              'Basic captions',
              'Top 5 photo selection'
            ],
            limits: {
              maxPhotos: 10,
              dailyLimit: 3,
              selectTop: 5
            }
          },
          {
            id: 'pro',
            name: 'Pro',
            monthlyPrice: 9.99,
            yearlyPrice: 79.99,
            features: [
              'Up to 30 photos per analysis',
              '50 analyses per day',
              'Advanced captions with hashtags',
              'Music recommendations',
              'Top 10 photo selection',
              'Priority processing'
            ],
            limits: {
              maxPhotos: 30,
              dailyLimit: 50,
              selectTop: 10
            }
          },
          {
            id: 'ultra',
            name: 'Ultra',
            monthlyPrice: 19.99,
            yearlyPrice: 149.99,
            features: [
              'Up to 50 photos per analysis',
              'Unlimited analyses',
              'All Pro features',
              'No watermarks',
              'API access',
              'Priority support'
            ],
            limits: {
              maxPhotos: 50,
              dailyLimit: 999,
              selectTop: 10
            }
          }
        ]
      }
    });
  } catch (error) {
    console.error('[Plans] Error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to fetch plans.'
    });
  }
});

/**
 * @route   POST /api/subscription/checkout
 * @desc    Create Stripe checkout session
 * @access  Private
 */
router.post('/checkout', authenticate, async (req, res) => {
  try {
    const { plan, interval, replaceExisting } = req.body; // plan: 'pro' or 'ultra', interval: 'monthly' or 'yearly'
    
    console.log(`[Stripe] 💳 Creating checkout: user=${req.user.email}, plan=${plan}, interval=${interval}`);
    
    // Validate plan
    if (!['pro', 'ultra'].includes(plan)) {
      return res.status(400).json({
        success: false,
        error: 'Invalid plan. Choose "pro" or "ultra".',
        code: 'INVALID_PLAN'
      });
    }
    
    // Validate interval
    if (!['monthly', 'yearly'].includes(interval)) {
      return res.status(400).json({
        success: false,
        error: 'Invalid interval. Choose "monthly" or "yearly".',
        code: 'INVALID_INTERVAL'
      });
    }
    
    const priceId = PRICES[plan][interval];
    
    if (!priceId) {
      return res.status(400).json({
        success: false,
        error: 'Price not configured for this plan.',
        code: 'PRICE_NOT_FOUND'
      });
    }

    // Validate config: priceId must be a Stripe Price ID (price_...)
    if (!assertPriceId(priceId, `${plan}_${interval}`)) {
      return res.status(500).json({
        success: false,
        error: 'Server Stripe price configuration is invalid. Please contact support.',
        code: 'INVALID_STRIPE_PRICE_CONFIG'
      });
    }

    
    // Get or create Stripe customer
    let customerId = req.user.stripeCustomerId;
    
    if (!customerId) {
      console.log('[Stripe] Creating new customer...');
      const customer = await stripe.customers.create({
        email: req.user.email,
        metadata: {
          userId: req.user._id.toString()
        }
      });
      customerId = customer.id;
      
      // Save customer ID to user
      await User.findByIdAndUpdate(req.user._id, {
        stripeCustomerId: customerId
      });
    }
    
    // ============================================
    // FIX #1: Robust URL handling for Stripe + iOS deep linking
    // Stripe REQUIRES valid http/https URLs
    // We use a redirect page that triggers iOS deep links (creato://)
    // ============================================
    
    // Stripe requires http/https URLs. These success/cancel pages live on the BACKEND host.
    // Set PUBLIC_BASE_URL in env for production (e.g. https://api.yourdomain.com).
    const baseUrl = process.env.PUBLIC_BASE_URL && process.env.PUBLIC_BASE_URL.startsWith('http')
      ? process.env.PUBLIC_BASE_URL
      : `${req.protocol}://${req.get('host')}`;
    
    console.log(`[Stripe] Using base URL: ${baseUrl}`);
    if ((process.env.NODE_ENV || '').toLowerCase() !== 'production' && process.env.PUBLIC_BASE_URL) {
      console.log(`[Stripe] ℹ️ Dev mode: PUBLIC_BASE_URL must be reachable from the device (use a public https tunnel if running locally).`);
    }
    
    // Build success and cancel URLs
    // For iOS deep linking, the web page at these URLs should redirect to:
    // - creato://subscription/success?session_id=XXX
    // - creato://subscription/cancel
    let successUrl = req.body.successUrl;
    let cancelUrl = req.body.cancelUrl;
    
    // Validate and ensure URLs are properly formed
    const isValidUrl = (url) => {
      if (!url) return false;
      try {
        const parsed = new URL(url);
        return parsed.protocol === 'http:' || parsed.protocol === 'https:';
      } catch {
        return false;
      }
    };
    
    if (!isValidUrl(successUrl)) {
      // Use web URL that will redirect to creato://success deep link
      successUrl = `${baseUrl}/subscription/success?session_id={CHECKOUT_SESSION_ID}`;
    }
    if (!isValidUrl(cancelUrl)) {
      // Use web URL that will redirect to creato://cancel deep link
      cancelUrl = `${baseUrl}/subscription/cancel`;
    }
    
    console.log(`[Stripe] ✅ Success URL: ${successUrl}`);
    console.log(`[Stripe] ✅ Cancel URL: ${cancelUrl}`);

    // ============================================
    // Switching plans: require explicit confirmation
    // If user already has an active subscription, only allow creating a new checkout
    // if client asks to replace it (replaceExisting=true). We cancel the old subscription now.
    // ============================================
    if (req.user.stripeSubscriptionId) {
      // Disallow buying the same plan again
      if (String(req.user.plan) === String(plan)) {
        return res.status(409).json({
          success: false,
          error: 'You are already subscribed to this plan.',
          code: 'ALREADY_ON_PLAN'
        });
      }

      if (!replaceExisting) {
        return res.status(409).json({
          success: false,
          error: 'An active subscription exists. Confirm replacement to switch plans.',
          code: 'SUBSCRIPTION_EXISTS'
        });
      }

      console.log(`[Stripe] 🔁 Replacing existing subscription: ${req.user.stripeSubscriptionId}`);

      try {
        await stripe.subscriptions.del(req.user.stripeSubscriptionId);
      } catch (e) {
        console.warn('[Stripe] ⚠️ Failed to cancel existing subscription (continuing):', e.message);
      }

      // Update user immediately; webhook will also reconcile.
      await User.findByIdAndUpdate(req.user._id, {
        plan: 'free',
        stripeSubscriptionId: null,
        subscriptionStatus: null,
        subscriptionEndsAt: null,
        cancelAtPeriodEnd: false
      });
    }
    
    // Create checkout session
    const session = await stripe.checkout.sessions.create({
      customer: customerId,
      mode: 'subscription',
      payment_method_types: ['card'],
      line_items: [
        {
          price: priceId,
          quantity: 1
        }
      ],
      success_url: successUrl,
      cancel_url: cancelUrl,
      subscription_data: {
        metadata: {
          userId: req.user._id.toString(),
          plan
        }
      },
      allow_promotion_codes: true
    });
    
    console.log(`[Stripe] ✅ Checkout session created: ${session.id}`);
    
    res.json({
      success: true,
      data: {
        sessionId: session.id,
        url: session.url
      }
    });
    
  } catch (error) {
    console.error('[Stripe Checkout] Error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to create checkout session.',
      code: 'CHECKOUT_ERROR'
    });
  }
});

/**
 * @route   GET /api/subscription/success
 * @desc    Verify checkout session and upgrade user (mobile callback)
 * @access  Public (session_id is validated with Stripe)
 */
router.get('/success', async (req, res) => {
  const sessionId = req.query.session_id || req.query.sessionId;

  if (!sessionId) {
    return res.status(400).json({
      success: false,
      error: 'session_id is required.'
    });
  }

  try {
    const result = await verifyCheckoutSession(sessionId);
    res.json({
      success: true,
      message: 'Subscription verified successfully.',
      data: result
    });
  } catch (error) {
    console.error('[Stripe] ❌ Session verification failed:', error.message);
    res.status(400).json({
      success: false,
      error: error.message || 'Failed to verify session'
    });
  }
});

/**
 * @route   GET /api/subscription/status
 * @desc    Get current subscription status
 * @access  Private
 */
router.get('/status', authenticate, async (req, res) => {
  try {
    const user = req.user;
    
    let subscriptionDetails = null;
    
    if (user.stripeSubscriptionId) {
      try {
        const subscription = await stripe.subscriptions.retrieve(user.stripeSubscriptionId);
        subscriptionDetails = {
          status: subscription.status,
          currentPeriodStart: new Date(subscription.current_period_start * 1000),
          currentPeriodEnd: new Date(subscription.current_period_end * 1000),
          cancelAtPeriodEnd: subscription.cancel_at_period_end
        };
      } catch (stripeError) {
        console.error('[Stripe] Failed to fetch subscription:', stripeError.message);
      }
    }
    
    res.json({
      success: true,
      data: {
        plan: user.plan,
        subscriptionStatus: user.subscriptionStatus,
        subscriptionEndsAt: user.subscriptionEndsAt,
        cancelAtPeriodEnd: Boolean(user.cancelAtPeriodEnd),
        stripeDetails: subscriptionDetails,
        limits: user.planLimits
      }
    });
    
  } catch (error) {
    console.error('[Subscription Status] Error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to fetch subscription status.'
    });
  }
});

/**
 * @route   POST /api/subscription/portal
 * @desc    Create Stripe customer portal session
 * @access  Private
 */
router.post('/portal', authenticate, async (req, res) => {
  try {
    if (!req.user.stripeCustomerId) {
      return res.status(400).json({
        success: false,
        error: 'No subscription found.',
        code: 'NO_SUBSCRIPTION'
      });
    }
    
    const session = await stripe.billingPortal.sessions.create({
      customer: req.user.stripeCustomerId,
      return_url: req.body.returnUrl || `${process.env.FRONTEND_URL}/settings`
    });
    
    res.json({
      success: true,
      data: { url: session.url }
    });
    
  } catch (error) {
    console.error('[Portal] Error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to create portal session.'
    });
  }
});

/**
 * @route   POST /api/subscription/cancel
 * @desc    Cancel subscription at period end
 * @access  Private
 */
router.post('/cancel', authenticate, async (req, res) => {
  try {
    if (!req.user.stripeSubscriptionId) {
      return res.status(400).json({
        success: false,
        error: 'No active subscription to cancel.',
        code: 'NO_SUBSCRIPTION'
      });
    }
    
    console.log(`[Stripe] ❌ Scheduling cancellation for user: ${req.user.email}`);
    
    // Cancel at period end (don't revoke access immediately)
    const subscription = await stripe.subscriptions.update(
      req.user.stripeSubscriptionId,
      { cancel_at_period_end: true }
    );
    
    // Update user
    await User.findByIdAndUpdate(req.user._id, {
      // Stripe status may still be "active" here; store a clearer transitional state for the app UI.
      subscriptionStatus: 'canceling',
      subscriptionEndsAt: new Date(subscription.current_period_end * 1000),
      cancelAtPeriodEnd: true
    });
    
    res.json({
      success: true,
      message: 'Subscription will be canceled at the end of the billing period.',
      data: {
        endsAt: new Date(subscription.current_period_end * 1000),
        cancelAtPeriodEnd: true
      }
    });
    
  } catch (error) {
    console.error('[Cancel] Error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to cancel subscription.'
    });
  }
});

/**
 * @route   POST /api/subscription/resume
 * @desc    Resume subscription (turn off cancel at period end)
 * @access  Private
 */
router.post('/resume', authenticate, async (req, res) => {
  try {
    if (!req.user.stripeSubscriptionId) {
      return res.status(400).json({
        success: false,
        error: 'No active subscription to resume.',
        code: 'NO_SUBSCRIPTION'
      });
    }

    console.log(`[Stripe] ✅ Resuming subscription for user: ${req.user.email}`);

    const subscription = await stripe.subscriptions.update(
      req.user.stripeSubscriptionId,
      { cancel_at_period_end: false }
    );

    await User.findByIdAndUpdate(req.user._id, {
      subscriptionStatus: subscription.status,
      subscriptionEndsAt: new Date(subscription.current_period_end * 1000),
      cancelAtPeriodEnd: Boolean(subscription.cancel_at_period_end)
    });

    res.json({
      success: true,
      message: 'Subscription resumed.',
      data: {
        endsAt: new Date(subscription.current_period_end * 1000),
        cancelAtPeriodEnd: Boolean(subscription.cancel_at_period_end)
      }
    });
  } catch (error) {
    console.error('[Resume] Error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to resume subscription.'
    });
  }
});

/**
 * @route   POST /api/subscription/webhook
 * @desc    Handle Stripe webhooks
 * @access  Public (verified by signature)
 */
router.post('/webhook', express.raw({ type: 'application/json' }), async (req, res) => {
  const sig = req.headers['stripe-signature'];
  
  let event;
  
  try {
    const payload = req.rawBody || req.body;
    event = stripe.webhooks.constructEvent(
      payload,
      sig,
      process.env.STRIPE_WEBHOOK_SECRET
    );
  } catch (err) {
    console.error('[Webhook] ❌ Signature verification failed:', err.message);
    return res.status(400).send(`Webhook Error: ${err.message}`);
  }
  
  console.log(`[Webhook] 📥 Received event: ${event.type}`);
  
  try {
    switch (event.type) {
      case 'checkout.session.completed': {
        const session = event.data.object;
        await handleCheckoutComplete(session);
        break;
      }
      
      case 'customer.subscription.updated': {
        const subscription = event.data.object;
        await handleSubscriptionUpdate(subscription);
        break;
      }
      
      case 'customer.subscription.deleted': {
        const subscription = event.data.object;
        await handleSubscriptionDeleted(subscription);
        break;
      }
      
      case 'invoice.payment_failed': {
        const invoice = event.data.object;
        await handlePaymentFailed(invoice);
        break;
      }
      
      case 'invoice.payment_succeeded': {
        const invoice = event.data.object;
        await handlePaymentSucceeded(invoice);
        break;
      }
      
      default:
        console.log(`[Webhook] Unhandled event type: ${event.type}`);
    }
    
    res.json({ received: true });
    
  } catch (error) {
    console.error(`[Webhook] Error handling ${event.type}:`, error);
    res.status(500).json({ error: 'Webhook handler failed' });
  }
});

// ============================================
// WEBHOOK HANDLERS
// ============================================

async function handleCheckoutComplete(session) {
  console.log('[Webhook] ✅ Checkout completed:', session.id);
  
  const subscriptionId = session.subscription;
  const customerId = session.customer;
  
  // Get subscription details
  const subscription = await stripe.subscriptions.retrieve(subscriptionId);
  const plan = subscription.metadata.plan || 'pro';
  
  // Find user by customer ID
  const user = await User.findOne({ stripeCustomerId: customerId });
  
  if (!user) {
    console.error('[Webhook] User not found for customer:', customerId);
    return;
  }
  
  // Update user subscription
  await User.findByIdAndUpdate(user._id, {
    plan,
    stripeSubscriptionId: subscriptionId,
    subscriptionStatus: 'active',
    subscriptionEndsAt: new Date(subscription.current_period_end * 1000),
    cancelAtPeriodEnd: false
  });
  
  console.log(`[Webhook] User ${user.email} upgraded to ${plan}`);
}

async function handleSubscriptionUpdate(subscription) {
  console.log('[Webhook] 🔄 Subscription updated:', subscription.id);
  
  const user = await User.findOne({ stripeSubscriptionId: subscription.id });
  
  if (!user) {
    console.error('[Webhook] User not found for subscription:', subscription.id);
    return;
  }
  
  const plan = subscription.metadata.plan || user.plan;
  
  const derivedStatus =
    subscription.cancel_at_period_end && subscription.status === 'active'
      ? 'canceling'
      : subscription.status;

  await User.findByIdAndUpdate(user._id, {
    plan,
    subscriptionStatus: derivedStatus,
    subscriptionEndsAt: new Date(subscription.current_period_end * 1000),
    cancelAtPeriodEnd: Boolean(subscription.cancel_at_period_end)
  });
  
  console.log(`[Webhook] Updated user ${user.email}: status=${subscription.status}`);
}

async function handleSubscriptionDeleted(subscription) {
  console.log('[Webhook] 🗑️ Subscription deleted:', subscription.id);
  
  const user = await User.findOne({ stripeSubscriptionId: subscription.id });
  
  if (!user) {
    console.error('[Webhook] User not found for subscription:', subscription.id);
    return;
  }
  
  // Downgrade to free
  await User.findByIdAndUpdate(user._id, {
    plan: 'free',
    stripeSubscriptionId: null,
    subscriptionStatus: null,
    subscriptionEndsAt: null,
    cancelAtPeriodEnd: false
  });
  
  console.log(`[Webhook] User ${user.email} downgraded to free`);
}

async function handlePaymentFailed(invoice) {
  console.log('[Webhook] ❌ Payment failed:', invoice.id);
  
  const user = await User.findOne({ stripeCustomerId: invoice.customer });
  
  if (!user) return;
  
  await User.findByIdAndUpdate(user._id, {
    subscriptionStatus: 'past_due'
  });
  
  // TODO: Send email notification about failed payment
  console.log(`[Webhook] User ${user.email} payment failed`);
}

async function handlePaymentSucceeded(invoice) {
  console.log('[Webhook] ✅ Payment succeeded:', invoice.id);
  
  const user = await User.findOne({ stripeCustomerId: invoice.customer });
  
  if (!user) return;
  
  // If was past_due, restore active status
  if (user.subscriptionStatus === 'past_due') {
    await User.findByIdAndUpdate(user._id, {
      subscriptionStatus: 'active'
    });
    console.log(`[Webhook] User ${user.email} payment restored`);
  }
}

/**
 * Verify a checkout session directly with Stripe and upgrade the user.
 * Useful when the mobile client pings the server after a successful redirect.
 */
async function verifyCheckoutSession(sessionId) {
  const session = await stripe.checkout.sessions.retrieve(sessionId);

  if (!session) {
    throw new Error('Checkout session not found');
  }

  if (session.payment_status !== 'paid') {
    throw new Error('Payment not completed yet');
  }

  await handleCheckoutComplete(session);

  const subscriptionId = typeof session.subscription === 'string'
    ? session.subscription
    : session.subscription?.id;

  const plan = session.subscription?.metadata?.plan
    || session.metadata?.plan
    || 'pro';

  return {
    sessionId,
    subscriptionId,
    plan
  };
}

/**
 * @route   POST /api/subscription/restore-purchase
 * @desc    Restore purchases (for mobile apps)
 * @access  Private
 */
router.post('/restore-purchase', authenticate, async (req, res) => {
  try {
    const { platform, receipt } = req.body; // platform: 'ios' or 'android'
    
    console.log(`[Restore] Attempting restore for ${req.user.email} on ${platform}`);
    
    // TODO: Validate receipt with Apple/Google
    // This is a placeholder - implement actual receipt validation
    
    if (platform === 'ios') {
      // Validate with Apple
      // https://developer.apple.com/documentation/storekit/in-app_purchase/validating_receipts_with_the_app_store
    } else if (platform === 'android') {
      // Validate with Google Play
      // https://developers.google.com/android-publisher/api-ref/rest
    }
    
    // Check Stripe for any subscriptions
    if (req.user.stripeCustomerId) {
      const subscriptions = await stripe.subscriptions.list({
        customer: req.user.stripeCustomerId,
        status: 'active'
      });
      
      if (subscriptions.data.length > 0) {
        const sub = subscriptions.data[0];
        const plan = sub.metadata.plan || 'pro';
        
        await User.findByIdAndUpdate(req.user._id, {
          plan,
          stripeSubscriptionId: sub.id,
          subscriptionStatus: 'active',
          subscriptionEndsAt: new Date(sub.current_period_end * 1000)
        });
        
        return res.json({
          success: true,
          message: 'Subscription restored successfully.',
          data: {
            plan,
            expiresAt: new Date(sub.current_period_end * 1000)
          }
        });
      }
    }
    
    res.json({
      success: false,
      message: 'No active subscription found to restore.',
      code: 'NO_SUBSCRIPTION'
    });
    
  } catch (error) {
    console.error('[Restore] Error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to restore purchase.'
    });
  }
});

module.exports = router;
module.exports.verifyCheckoutSession = verifyCheckoutSession;
