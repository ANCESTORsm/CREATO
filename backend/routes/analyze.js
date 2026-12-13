const express = require('express');
const multer = require('multer');
const sharp = require('sharp');
const { authenticate, checkUsageLimit } = require('../middleware/auth');
const { processImageBatch, generateMusicParamsFromImages, BATCH_SIZE } = require('../services/openai');
const { getVibeBasedRecommendations, resolveMusicSuggestions } = require('../services/itunes');
const SavedSession = require('../models/SavedSession');
const User = require('../models/User');

const router = express.Router();

// ============================================
// PLAN LIMITS
// ============================================
const PLAN_LIMITS = {
  free: { maxPhotos: 10, selectTop: 5 },
  pro: { maxPhotos: 30, selectTop: 10 },
  ultra: { maxPhotos: 50, selectTop: 10 }
};

const parseBoolean = (value) => value === true || value === 'true' || value === 1 || value === '1';
const normalizeMusicStyle = (value) => (typeof value === 'string' ? value.trim().toLowerCase() : '');
const applyMusicStyleOverride = (musicParams, musicStyle, musicText) => {
  if (!musicParams) musicParams = {};
  const style = normalizeMusicStyle(musicStyle);
  if (!style || style === 'auto') return musicParams;

  const map = {
    pop: { genres: ['pop'], mood: 'upbeat' },
    lofi: { genres: ['lo-fi', 'chill'], mood: 'chill' },
    rock: { genres: ['rock', 'alt-rock'], mood: 'energetic' },
    jazz: { genres: ['jazz'], mood: 'smooth' },
    electronic: { genres: ['electronic', 'edm'], mood: 'driving' },
    classical: { genres: ['classical'], mood: 'cinematic' }
  };

  if (style === 'custom') {
    const text = (musicText || '').toString().trim();
    return {
      ...musicParams,
      genres: musicParams.genres || ['pop', 'indie'],
      mood: text || musicParams.mood || 'chill'
    };
  }

  const override = map[style];
  if (!override) return musicParams;
  return {
    ...musicParams,
    genres: override.genres,
    mood: musicParams.mood || override.mood
  };
};
const rotateBy = (arr, offset) => {
  const a = Array.isArray(arr) ? arr : [];
  if (!a.length) return a;
  const n = ((offset % a.length) + a.length) % a.length;
  if (n === 0) return a;
  return a.slice(n).concat(a.slice(0, n));
};
const dedupeSongs = (songs) => {
  const seen = new Set();
  return (songs || []).filter(song => {
    const key = (song.trackId || song.spotifyId || song.name || song.title || '') + '|' + (song.artist || '');
    const normalized = key.toLowerCase().trim();
    if (!normalized) return false;
    if (seen.has(normalized)) return false;
    seen.add(normalized);
    return true;
  });
};

// Persist lightweight progress so the client can poll while the main request is in-flight.
const updateProgress = async (sessionId, stage, percent = null) => {
  if (!sessionId) return;
  try {
    const payload = { progressStage: stage, progressUpdatedAt: new Date() };
    if (typeof percent === 'number') payload.progressPercent = Math.max(0, Math.min(1, percent));
    await SavedSession.findByIdAndUpdate(sessionId, payload);
  } catch {
    // best-effort
  }
};

// Lightweight perceptual hash (aHash) for near-duplicate detection (64-bit).
// Helps avoid selecting the same/very-similar photos in the same post.
const computeAHashHex = async (jpegBuffer) => {
  try {
    const { data } = await sharp(jpegBuffer)
      .resize(8, 8, { fit: 'fill' })
      .grayscale()
      .raw()
      .toBuffer({ resolveWithObject: true });

    if (!data || data.length < 64) return null;
    let sum = 0;
    for (let i = 0; i < 64; i++) sum += data[i];
    const avg = sum / 64;

    let bits = 0n;
    for (let i = 0; i < 64; i++) {
      if (data[i] >= avg) {
        bits |= (1n << BigInt(63 - i));
      }
    }
    return bits.toString(16).padStart(16, '0');
  } catch {
    return null;
  }
};

// ============================================
// MULTER CONFIG FOR IMAGE UPLOADS
// ============================================
const storage = multer.memoryStorage();
const upload = multer({
  storage,
  limits: {
    fileSize: 10 * 1024 * 1024, // 10MB per file
    files: 50 // Max 50 files
  },
  fileFilter: (req, file, cb) => {
    // Accept only images
    if (file.mimetype.startsWith('image/')) {
      cb(null, true);
    } else {
      cb(new Error('Only image files are allowed'), false);
    }
  }
});

/**
 * @route   POST /api/analyze
 * @desc    Analyze images and get curated results
 * @access  Private
 * 
 * Request body can be:
 * 1. multipart/form-data with 'images' field (file uploads)
 * 2. JSON with 'images' array of base64 strings
 */
router.post('/', authenticate, checkUsageLimit, async (req, res) => {
  const startTime = Date.now();
  let session = null;
  
  try {
    console.log('\n' + '='.repeat(70));
    console.log('[Analyze] 🚀 NEW ANALYSIS REQUEST');
    console.log(`[Analyze] User: ${req.user.email} (${req.user.plan})`);
    console.log('='.repeat(70));
    
    // Get user plan limits
    const planLimit = PLAN_LIMITS[req.user.plan] || PLAN_LIMITS.free;
    console.log(`[Analyze] Plan limits: maxPhotos=${planLimit.maxPhotos}, selectTop=${planLimit.selectTop}`);
    
    // Extract images from request
    let images = [];
    
    if (req.body.images && Array.isArray(req.body.images)) {
      // JSON request with base64 images
      console.log('[Analyze] Processing JSON request with base64 images');
      images = req.body.images.map((img, index) => ({
        base64: img.base64 || img.data || img,
        mimeType: img.mimeType || 'image/jpeg',
        originalIndex: index
      }));
    } else {
      return res.status(400).json({
        success: false,
        error: 'No images provided. Send images as JSON array or multipart form data.',
        code: 'NO_IMAGES'
      });
    }
    
    console.log(`[Analyze] Total images received: ${images.length}`);
    
    // ============================================
    // VALIDATION: Check plan limits
    // ============================================
    if (images.length === 0) {
      return res.status(400).json({
        success: false,
        error: 'At least one image is required.',
        code: 'NO_IMAGES'
      });
    }
    
    if (images.length > planLimit.maxPhotos) {
      console.log(`[Analyze] ❌ Rejected: ${images.length} images exceeds limit of ${planLimit.maxPhotos}`);
      return res.status(400).json({
        success: false,
        error: `Your ${req.user.plan} plan allows maximum ${planLimit.maxPhotos} images. You sent ${images.length}.`,
        code: 'LIMIT_EXCEEDED',
        limit: planLimit.maxPhotos,
        received: images.length,
        upgradeTo: req.user.plan === 'free' ? 'pro' : 'ultra'
      });
    }
    
    // Get user preferences for selection count
    const selectTop = req.body.selectTop || 
                      req.user.preferences?.defaultCarouselSize || 
                      Math.min(planLimit.selectTop, images.length);
    
    console.log(`[Analyze] Will select top ${selectTop} images`);

    // Optional variety controls (from iOS Shuffle)
    const shuffleSeed = Number.isFinite(req.body.shuffleSeed) ? req.body.shuffleSeed : null;
    const excludeOriginalIndexes = Array.isArray(req.body.excludeOriginalIndexes) ? req.body.excludeOriginalIndexes : [];
    const isShuffle = parseBoolean(req.body.isShuffle);

    const mode = (req.body.mode || 'post').toString();
    const needsMusic = req.body.needsMusic === undefined ? true : parseBoolean(req.body.needsMusic);
    const musicStyle = req.body.musicStyle;
    const musicText = req.body.musicText;
    const language = (req.body.language || 'en').toString().trim().toLowerCase();
    const clientSessionId = (req.body.clientSessionId || '').toString().trim() || null;

    
    // ============================================
    // CREATE SESSION (Processing state)
    // ============================================
    session = await SavedSession.create({
      userId: req.user._id,
      title: req.body.title || `Analysis ${new Date().toLocaleDateString()}`,
      status: 'processing',
      clientSessionId,
      progressStage: 'created',
      progressPercent: 0.05,
      progressUpdatedAt: new Date(),
      totalImagesUploaded: images.length,
      imagesSelected: selectTop
    });
    
    console.log(`[Analyze] Created session: ${session._id}`);
    
    // ============================================
    // PREPROCESS IMAGES
    // ============================================
    console.log('[Analyze] 🖼️ Preprocessing images...');
    await updateProgress(session._id, 'preprocessing', 0.15);
    
    const processedImages = await Promise.all(
      images.map(async (img, index) => {
        try {
          // Decode base64 if needed
          let buffer;
          if (typeof img.base64 === 'string') {
            // Remove data URL prefix if present
            const base64Data = img.base64.replace(/^data:image\/\w+;base64,/, '');
            buffer = Buffer.from(base64Data, 'base64');
          } else {
            buffer = img.base64;
          }
          
          // Resize for API (max 1024px on longest side, compress)
          const resized = await sharp(buffer)
            .resize(1024, 1024, { fit: 'inside', withoutEnlargement: true })
            .jpeg({ quality: 80 })
            .toBuffer();

          const fingerprint = await computeAHashHex(resized);
          
          return {
            base64: resized.toString('base64'),
            mimeType: 'image/jpeg',
            originalIndex: index,
            fingerprint,
            originalBuffer: buffer // Keep original for saving
          };
        } catch (err) {
          console.error(`[Analyze] ⚠️ Image ${index} preprocessing failed:`, err.message);
          return null;
        }
      })
    );
    
    // Filter out failed images
    const validImages = processedImages.filter(img => img !== null);
    console.log(`[Analyze] Valid images after preprocessing: ${validImages.length}/${images.length}`);
    
    if (validImages.length === 0) {
      await SavedSession.findByIdAndUpdate(session._id, { 
        status: 'failed',
        processingDetails: { errors: [{ message: 'All images failed preprocessing' }] }
      });
      
      return res.status(400).json({
        success: false,
        error: 'All images failed to process. Please ensure they are valid image files.',
        code: 'PROCESSING_FAILED'
      });
    }

    // ============================================
    // MUSIC MATCH MODE: skip scoring/ordering; only derive music params + recommendations
    // ============================================
    if (mode === 'musicMatch' || mode === 'music_match') {
      console.log('\n[Analyze] 🎵 Music Match mode: generating music params (no photo scoring/order)...');
      await updateProgress(session._id, 'music_match_ai', 0.45);

      const musicPack = await generateMusicParamsFromImages(validImages, { musicStyle, musicText });
      const effectiveMusicParams = applyMusicStyleOverride(musicPack.musicParams, musicStyle, musicText);

      let songs = [];
      try {
        await updateProgress(session._id, 'music_match_spotify', 0.75);
        songs = await getVibeBasedRecommendations({ musicParams: effectiveMusicParams, limit: 20 });
      } catch (spotifyError) {
        console.error('[Analyze] ⚠️ Spotify error:', spotifyError.message);
      }

      songs = dedupeSongs(songs).slice(0, 10);
      const moodLabel = (effectiveMusicParams?.mood || '').toString().trim();
      const genreLabel = Array.isArray(effectiveMusicParams?.genres) && effectiveMusicParams.genres.length
        ? effectiveMusicParams.genres[0]
        : '';
      songs = songs.map((song, i) => ({
        ...song,
        matchReason: song.matchReason || [genreLabel, moodLabel].filter(Boolean).join(' • ') || `Music Match #${i + 1}`
      }));

      const selectedImagesWithData = validImages.map((img, position) => ({
        originalIndex: img.originalIndex,
        score: 0,
        carouselPosition: position + 1,
        imageData: img.originalBuffer?.toString('base64') || img.base64,
        mimeType: 'image/jpeg',
        tags: [],
        analysis: null,
        reasoning: null
      }));

      const processingTime = Date.now() - startTime;

      await SavedSession.findByIdAndUpdate(session._id, {
        status: 'completed',
        selectedImages: selectedImagesWithData,
        imagesSelected: selectedImagesWithData.length,
        imageSets: null,
        progressStage: 'completed',
        progressPercent: 1,
        progressUpdatedAt: new Date(),
        vibe: musicPack.vibe || null,
        caption: null,
        captionSets: null,
        hashtags: [],
        songs: songs.map(song => ({
          ...song,
          matchReason: song.matchReason || `Matches the ${musicPack?.vibe?.primary || 'creative'} vibe`
        })),
        songSets: null,
        musicSearchParams: effectiveMusicParams,
        carouselOrder: null,
        processingDetails: { processingTimeMs: processingTime, mode: 'musicMatch' }
      });

      if (isShuffle) {
        await req.user.incrementShuffleUsage();
      } else {
        await req.user.incrementUsage();
      }

      return res.json({
        success: true,
        message: 'Analysis complete',
        data: {
          sessionId: session._id,
          totalImagesAnalyzed: validImages.length,
          imagesSelected: selectedImagesWithData.length,
          selectedImages: selectedImagesWithData.map(img => ({
            originalIndex: img.originalIndex,
            score: img.score,
            carouselPosition: img.carouselPosition,
            tags: img.tags
          })),
          imageSets: null,
          allScores: null,
          vibe: musicPack.vibe || null,
          caption: null,
          captionSets: null,
          hashtags: [],
          carouselOrder: null,
          songs,
          songSets: null,
          processingTimeMs: processingTime,
          remainingAnalyses: req.user.getRemainingAnalyses(),
          remainingShuffles: req.user.getRemainingShuffles()
        }
      });
    }
    
    // ============================================
    // BATCH PROCESSING (THE CORE LOGIC)
    // ============================================
    console.log('\n[Analyze] 🤖 Starting AI batch processing...');
    await updateProgress(session._id, 'ai_scoring', 0.35);
    
		    const analysisResult = await processImageBatch(
		      validImages,
		      selectTop,
		      {
		        shuffleSeed,
		        excludeOriginalIndexes,
		        title: req.body.title,
		        mode,
		        isShuffle,
            language
		      }
		    );
    
    console.log(`[Analyze] ✅ Analysis complete. Selected ${analysisResult.selectedImages.length} images`);
    
    // ============================================
    // GET MUSIC RECOMMENDATIONS
    // ============================================
		    console.log('[Analyze] 🎵 Fetching music recommendations...');
        await updateProgress(session._id, 'spotify', 0.8);
	    
	    let songs = [];
	    const effectiveMusicParams = applyMusicStyleOverride(analysisResult.musicParams, musicStyle, musicText);
	    try {
	      if (needsMusic) {
	        songs = await getVibeBasedRecommendations({
	          musicParams: effectiveMusicParams,
	          limit: isShuffle ? 20 : 10
	        });
	        console.log(`[Analyze] ✅ Got ${songs.length} song recommendations`);
	      }
	    } catch (spotifyError) {
	      console.error('[Analyze] ⚠️ Spotify error:', spotifyError.message);
	      // Continue without music - it's not critical
	    }

	    songs = dedupeSongs(songs);
	    if (isShuffle && songs.length > 5) {
	      const offset = Number.isFinite(shuffleSeed) ? shuffleSeed : Math.floor(Math.random() * songs.length);
	      songs = rotateBy(songs, offset).slice(0, 5);
	    } else {
	      songs = songs.slice(0, 5);
	    }

	    // Provide a short per-track label for the mobile UI (no Spotify URLs in card text)
	    const moodLabel = (effectiveMusicParams?.mood || analysisResult?.musicParams?.mood || '').toString().trim();
	    const genreLabel = Array.isArray(effectiveMusicParams?.genres) && effectiveMusicParams.genres.length
	      ? effectiveMusicParams.genres[0]
	      : '';
	    songs = songs.map((song, i) => ({
	      ...song,
	      matchReason: song.matchReason || [genreLabel, moodLabel].filter(Boolean).join(' • ') || `Music Match #${i + 1}`
	    }));

    // ============================================
    // NEW: Per-variation songs (avoid duplicates)
    // ============================================
    let songSets = null;
    try {
      if (analysisResult.musicSuggestions) {
        songSets = await resolveMusicSuggestions(analysisResult.musicSuggestions, 3);
        console.log('[Analyze] ✅ Built songSets for variations');
      }
    } catch (e) {
      console.error('[Analyze] ⚠️ songSets build error:', e.message);
    }
    
    // ============================================
    // PREPARE SELECTED IMAGES WITH DATA
    // ============================================
    const selectedImagesWithData = analysisResult.selectedImages.map((selected, position) => {
      const originalImage = validImages.find(img => img.originalIndex === selected.originalIndex);
      return {
        originalIndex: selected.originalIndex,
        score: selected.score,
        carouselPosition: position + 1,
        imageData: originalImage?.originalBuffer?.toString('base64') || originalImage?.base64,
        mimeType: 'image/jpeg',
        tags: selected.tags,
        analysis: selected.analysis,
        reasoning: selected.reasoning
      };
    });
    
    // ============================================
    // UPDATE SESSION WITH RESULTS
    // ============================================
    const processingTime = Date.now() - startTime;
    await updateProgress(session._id, 'finalizing', 0.92);
    
    await SavedSession.findByIdAndUpdate(session._id, {
      status: 'completed',
      selectedImages: selectedImagesWithData,
      imagesSelected: selectedImagesWithData.length,
      imageSets: analysisResult.imageSets || null,
      vibe: analysisResult.vibe,
      caption: analysisResult.caption,
      captionSets: analysisResult.captionSets || null,
      hashtags: analysisResult.hashtags,
      songs: songs.map(song => ({
        ...song,
        matchReason: `Matches the ${analysisResult.vibe?.primary || 'creative'} vibe`
      })),
      songSets: songSets || null,
      musicSearchParams: effectiveMusicParams,
      carouselOrder: analysisResult.carouselOrder,
      processingDetails: {
        ...analysisResult.processingDetails,
        processingTimeMs: processingTime
      },
      progressStage: 'completed',
      progressPercent: 1,
      progressUpdatedAt: new Date()
    });
    
    // ============================================
    // INCREMENT USER USAGE
    // ============================================
    if (isShuffle) {
      await req.user.incrementShuffleUsage();
    } else {
      await req.user.incrementUsage();
    }
    
    console.log('\n' + '='.repeat(70));
    console.log(`[Analyze] 🎉 ANALYSIS COMPLETE`);
    console.log(`[Analyze] Session: ${session._id}`);
    console.log(`[Analyze] Total time: ${(processingTime / 1000).toFixed(2)}s`);
    console.log('='.repeat(70) + '\n');
    
    // ============================================
    // RETURN RESPONSE
    // ============================================
    res.json({
      success: true,
      message: 'Analysis complete',
      data: {
        sessionId: session._id,
        totalImagesAnalyzed: validImages.length,
        imagesSelected: selectedImagesWithData.length,
        
        // Selected images (without full data for response size)
        selectedImages: selectedImagesWithData.map(img => ({
          originalIndex: img.originalIndex,
          score: img.score,
          carouselPosition: img.carouselPosition,
          tags: img.tags,
          analysis: img.analysis,
          reasoning: img.reasoning
          // imageData excluded - fetch separately if needed
        })),
        
        // ============================================
        // FIX #2: 3 distinct image sets for variety
        // Each set provides different photo combinations
        // ============================================
        imageSets: analysisResult.imageSets,
        
        // All scores for reference
        allScores: analysisResult.allScores.map(s => ({
          originalIndex: s.originalIndex,
          score: s.score,
          selected: s.originalIndex <= selectTop
        })),
        
        // Vibe and content
        vibe: analysisResult.vibe,
        caption: analysisResult.caption,
        captionSets: analysisResult.captionSets || null,
        hashtags: analysisResult.hashtags,
        carouselOrder: analysisResult.carouselOrder,
        
        // Music
        songs,
        songSets: songSets || null,
        
        // Metadata
        processingTimeMs: processingTime,
        remainingAnalyses: req.user.getRemainingAnalyses(),
        remainingShuffles: req.user.getRemainingShuffles()
      }
    });
    
  } catch (error) {
    console.error('[Analyze] ❌ FATAL ERROR:', error);
    
    // Update session to failed if it exists
    if (session) {
      await SavedSession.findByIdAndUpdate(session._id, {
        status: 'failed',
        progressStage: 'failed',
        progressPercent: 1,
        progressUpdatedAt: new Date(),
        processingDetails: {
          errors: [{ message: error.message, timestamp: new Date() }]
        }
      });
    }
    
    res.status(500).json({
      success: false,
      error: 'Analysis failed. Please try again.',
      code: 'ANALYSIS_ERROR',
      details: process.env.NODE_ENV === 'development' ? error.message : undefined
    });
  }
});

/**
 * @route   GET /api/analyze/sessions/client/:clientSessionId
 * @desc    Get processing progress by clientSessionId (polling)
 * @access  Private
 */
router.get('/sessions/client/:clientSessionId', authenticate, async (req, res) => {
  try {
    const clientSessionId = (req.params.clientSessionId || '').toString().trim();
    if (!clientSessionId) {
      return res.status(400).json({ success: false, error: 'clientSessionId is required', code: 'BAD_REQUEST' });
    }

    const session = await SavedSession.findOne({
      userId: req.user._id,
      clientSessionId
    }).select('_id status progressStage progressPercent progressUpdatedAt');

    if (!session) {
      return res.status(404).json({ success: false, error: 'Session not found', code: 'NOT_FOUND' });
    }

    return res.json({
      success: true,
      data: {
        sessionId: session._id,
        status: session.status,
        progressStage: session.progressStage || null,
        progressPercent: typeof session.progressPercent === 'number' ? session.progressPercent : null,
        progressUpdatedAt: session.progressUpdatedAt ? session.progressUpdatedAt.toISOString() : null
      }
    });
  } catch (error) {
    console.error('[Progress] Error:', error);
    return res.status(500).json({ success: false, error: 'Failed to fetch progress', code: 'FETCH_ERROR' });
  }
});

/**
 * @route   POST /api/analyze/upload
 * @desc    Analyze uploaded image files (multipart form)
 * @access  Private
 */
router.post('/upload', authenticate, checkUsageLimit, upload.array('images', 50), async (req, res) => {
  try {
    console.log('\n[Analyze] 📤 File upload request');
    
    if (!req.files || req.files.length === 0) {
      return res.status(400).json({
        success: false,
        error: 'No image files uploaded.',
        code: 'NO_FILES'
      });
    }
    
    console.log(`[Analyze] Received ${req.files.length} files`);
    
    // Convert uploaded files to base64 format
    const images = req.files.map((file, index) => ({
      base64: file.buffer.toString('base64'),
      mimeType: file.mimetype,
      originalIndex: index
    }));
    
    // Forward to main analyze endpoint logic
    req.body.images = images;
    
    // Re-route to main handler (a bit hacky but avoids code duplication)
    // In production, extract the analysis logic to a service
    const planLimit = PLAN_LIMITS[req.user.plan] || PLAN_LIMITS.free;
    
    if (images.length > planLimit.maxPhotos) {
      return res.status(400).json({
        success: false,
        error: `Your ${req.user.plan} plan allows maximum ${planLimit.maxPhotos} images.`,
        code: 'LIMIT_EXCEEDED',
        limit: planLimit.maxPhotos,
        received: images.length
      });
    }
    
    // Process (simplified - in production, share code with main endpoint)
    const selectTop = parseInt(req.body.selectTop) || Math.min(10, images.length);

    // Optional variety controls (from iOS Shuffle)
    const shuffleSeed = Number.isFinite(req.body.shuffleSeed) ? req.body.shuffleSeed : null;
    const excludeOriginalIndexes = Array.isArray(req.body.excludeOriginalIndexes) ? req.body.excludeOriginalIndexes : [];
    const isShuffle = parseBoolean(req.body.isShuffle);

    const mode = (req.body.mode || 'post').toString();
    const needsMusic = req.body.needsMusic === undefined ? true : parseBoolean(req.body.needsMusic);
    const musicStyle = req.body.musicStyle;
    const musicText = req.body.musicText;

    
    // Create session
    const session = await SavedSession.create({
      userId: req.user._id,
      status: 'processing',
      totalImagesUploaded: images.length
    });
    
    // Process images
    const processedImages = await Promise.all(
      images.map(async (img, index) => {
        const buffer = Buffer.from(img.base64, 'base64');
        const resized = await sharp(buffer)
          .resize(1024, 1024, { fit: 'inside' })
          .jpeg({ quality: 80 })
          .toBuffer();
        
        return {
          base64: resized.toString('base64'),
          mimeType: 'image/jpeg',
          originalIndex: index,
          originalBuffer: buffer
        };
      })
    );
    
    // Run analysis
    const analysisResult = await processImageBatch(processedImages, selectTop, { shuffleSeed, excludeOriginalIndexes, title: req.body.title, mode, isShuffle });
    
    // Get music
    let songs = [];
    const effectiveMusicParams = applyMusicStyleOverride(analysisResult.musicParams, musicStyle, musicText);
    try {
      if (needsMusic) {
        songs = await getVibeBasedRecommendations({ musicParams: effectiveMusicParams, limit: isShuffle ? 20 : 10 });
      }
    } catch (e) {
      console.log('[Analyze] Music fetch skipped');
    }

    songs = dedupeSongs(songs);
    if (isShuffle && songs.length > 5) {
      const offset = Number.isFinite(shuffleSeed) ? shuffleSeed : Math.floor(Math.random() * songs.length);
      songs = rotateBy(songs, offset).slice(0, 5);
    } else {
      songs = songs.slice(0, 5);
    }

    const moodLabel = (effectiveMusicParams?.mood || analysisResult?.musicParams?.mood || '').toString().trim();
    const genreLabel = Array.isArray(effectiveMusicParams?.genres) && effectiveMusicParams.genres.length
      ? effectiveMusicParams.genres[0]
      : '';
    songs = songs.map((song, i) => ({
      ...song,
      matchReason: song.matchReason || [genreLabel, moodLabel].filter(Boolean).join(' • ') || `Music Match #${i + 1}`
    }));

    // ============================================
    // NEW: Per-variation songs (avoid duplicates)
    // ============================================
    let songSets = null;
    try {
      if (analysisResult.musicSuggestions) {
        songSets = await resolveMusicSuggestions(analysisResult.musicSuggestions, 3);
        console.log('[Analyze] ✅ Built songSets for variations');
      }
    } catch (e) {
      console.error('[Analyze] ⚠️ songSets build error:', e.message);
    }
    
    // Save results
    const selectedImagesWithData = analysisResult.selectedImages.map((selected, position) => {
      const original = processedImages.find(img => img.originalIndex === selected.originalIndex);
      return {
        originalIndex: selected.originalIndex,
        score: selected.score,
        carouselPosition: position + 1,
        imageData: original?.originalBuffer?.toString('base64'),
        mimeType: 'image/jpeg',
        tags: selected.tags,
        analysis: selected.analysis,
        reasoning: selected.reasoning
      };
    });
    
    await SavedSession.findByIdAndUpdate(session._id, {
      status: 'completed',
      selectedImages: selectedImagesWithData,
      imagesSelected: selectedImagesWithData.length,
      imageSets: analysisResult.imageSets || null,
      vibe: analysisResult.vibe,
      caption: analysisResult.caption,
      captionSets: analysisResult.captionSets || null,
      hashtags: analysisResult.hashtags,
      songs: songs.map(song => ({
        ...song,
        matchReason: `Matches the ${analysisResult.vibe?.primary || 'creative'} vibe`
      })),
      songSets: songSets || null,
      musicSearchParams: effectiveMusicParams,
      carouselOrder: analysisResult.carouselOrder,
      processingDetails: analysisResult.processingDetails
    });
    
    if (isShuffle) {
      await req.user.incrementShuffleUsage();
    } else {
      await req.user.incrementUsage();
    }
    
    res.json({
      success: true,
      data: {
        sessionId: session._id,
        totalImagesAnalyzed: images.length,
        imagesSelected: selectedImagesWithData.length,
        selectedImages: selectedImagesWithData.map(img => ({
          originalIndex: img.originalIndex,
          score: img.score,
          carouselPosition: img.carouselPosition,
          tags: img.tags
        })),
        imageSets: analysisResult.imageSets,
        vibe: analysisResult.vibe,
        caption: analysisResult.caption,
        captionSets: analysisResult.captionSets || null,
        hashtags: analysisResult.hashtags,
        songs,
        songSets: songSets || null,
        remainingAnalyses: req.user.getRemainingAnalyses(),
        remainingShuffles: req.user.getRemainingShuffles()
      }
    });
    
  } catch (error) {
    console.error('[Analyze Upload] Error:', error);
    res.status(500).json({
      success: false,
      error: 'Upload analysis failed.',
      code: 'UPLOAD_ERROR'
    });
  }
});

/**
 * @route   GET /api/analyze/sessions
 * @desc    Get user's analysis sessions
 * @access  Private
 * @note    STRICT DATA ISOLATION - Only returns sessions for authenticated user
 */
router.get('/sessions', authenticate, async (req, res) => {
  try {
    const page = parseInt(req.query.page) || 1;
    const limit = parseInt(req.query.limit) || 10;
    const skip = (page - 1) * limit;
    
    // ============================================
    // STRICT DATA ISOLATION: Filter by userId
    // A user MUST NEVER receive another user's data
    // ============================================
    const userId = req.user._id;
    console.log(`[Sessions] 🔒 Fetching sessions for user: ${userId} (${req.user.email})`);
    
    const sessions = await SavedSession.find({ 
      userId: userId,  // STRICT: Only this user's sessions
      status: 'completed'
    })
      .sort({ createdAt: -1 })
      .skip(skip)
      .limit(limit)
      .select('-selectedImages.imageData'); // Exclude heavy data
    
    const total = await SavedSession.countDocuments({ 
      userId: userId,  // STRICT: Only this user's sessions
      status: 'completed'
    });
    
    console.log(`[Sessions] Found ${sessions.length} sessions (total: ${total}) for user: ${req.user.email}`);
    
    res.json({
      success: true,
      data: {
        sessions: sessions.map(s => s.getSummary()),
        pagination: {
          page,
          limit,
          total,
          pages: Math.ceil(total / limit)
        }
      }
    });
    
  } catch (error) {
    console.error('[Sessions] Error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to fetch sessions.',
      code: 'FETCH_ERROR'
    });
  }
});

/**
 * @route   GET /api/analyze/sessions/:id
 * @desc    Get specific session with full data
 * @access  Private
 */
router.get('/sessions/:id', authenticate, async (req, res) => {
  try {
    const session = await SavedSession.findOne({
      _id: req.params.id,
      userId: req.user._id
    });
    
    if (!session) {
      return res.status(404).json({
        success: false,
        error: 'Session not found.',
        code: 'NOT_FOUND'
      });
    }
    
    res.json({
      success: true,
      data: session
    });
    
  } catch (error) {
    console.error('[Session] Error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to fetch session.',
      code: 'FETCH_ERROR'
    });
  }
});

/**
 * @route   DELETE /api/analyze/sessions/:id
 * @desc    Delete a session
 * @access  Private
 */
router.delete('/sessions/:id', authenticate, async (req, res) => {
  try {
    const result = await SavedSession.findOneAndDelete({
      _id: req.params.id,
      userId: req.user._id
    });
    
    if (!result) {
      return res.status(404).json({
        success: false,
        error: 'Session not found.',
        code: 'NOT_FOUND'
      });
    }
    
    res.json({
      success: true,
      message: 'Session deleted.'
    });
    
  } catch (error) {
    console.error('[Delete Session] Error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to delete session.',
      code: 'DELETE_ERROR'
    });
  }
});

/**
 * @route   PUT /api/analyze/sessions/:id/favorite
 * @desc    Toggle favorite status
 * @access  Private
 */
router.put('/sessions/:id/favorite', authenticate, async (req, res) => {
  try {
    const session = await SavedSession.findOne({
      _id: req.params.id,
      userId: req.user._id
    });
    
    if (!session) {
      return res.status(404).json({
        success: false,
        error: 'Session not found.',
        code: 'NOT_FOUND'
      });
    }
    
    session.isFavorite = !session.isFavorite;
    await session.save();
    
    res.json({
      success: true,
      data: { isFavorite: session.isFavorite }
    });
    
  } catch (error) {
    console.error('[Favorite] Error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to update favorite status.',
      code: 'UPDATE_ERROR'
    });
  }
});

/**
 * @route   GET /api/analyze/shared/:shareLink
 * @desc    Get shared session (public)
 * @access  Public
 */
router.get('/shared/:shareLink', async (req, res) => {
  try {
    const session = await SavedSession.findByShareLink(req.params.shareLink);
    
    if (!session) {
      return res.status(404).json({
        success: false,
        error: 'Shared session not found.',
        code: 'NOT_FOUND'
      });
    }
    
    // Return limited data for shared view
    res.json({
      success: true,
      data: {
        title: session.title,
        vibe: session.vibe,
        caption: session.caption,
        captionSets: session.captionSets || null,
        imageSets: session.imageSets || null,
        selectedImages: session.selectedImages.map(img => ({
          carouselPosition: img.carouselPosition,
          imageData: img.imageData,
          tags: img.tags
        })),
        songs: session.songs,
        songSets: session.songSets || null,
        createdAt: session.createdAt
      }
    });
    
  } catch (error) {
    console.error('[Shared] Error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to fetch shared session.',
      code: 'FETCH_ERROR'
    });
  }
});

module.exports = router;
