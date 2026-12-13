const OpenAI = require('openai');

// Initialize OpenAI client
const openai = new OpenAI({
  apiKey: process.env.OPENAI_API_KEY
});

// Configuration
// GPT-5 family: use a cost-effective default with strong multimodal capability.
const MODEL = process.env.OPENAI_MODEL || 'gpt-5-mini';
const RAW_BATCH_SIZE = parseInt(process.env.OPENAI_BATCH_SIZE) || 5;
// GPT-5 responses can be verbose; keep batches smaller to reduce truncation risk.
const BATCH_SIZE = String(MODEL).startsWith('gpt-5') ? Math.min(RAW_BATCH_SIZE, 5) : RAW_BATCH_SIZE;

// OpenAI parameter compatibility:
// Some newer models (e.g. GPT-5) use `max_completion_tokens` instead of `max_tokens`.
const tokenLimitParam = (maxTokens) => {
  const model = String(MODEL || '').trim().toLowerCase();
  const useMaxCompletionTokens = model.startsWith('gpt-5');
  return useMaxCompletionTokens ? { max_completion_tokens: maxTokens } : { max_tokens: maxTokens };
};

// Some newer models (e.g. GPT-5) restrict sampling params (temperature/top_p).
// When unsupported, omit them and rely on defaults.
const samplingParams = ({ temperature, top_p } = {}) => {
  const model = String(MODEL || '').trim().toLowerCase();
  const isGpt5 = model.startsWith('gpt-5');
  if (isGpt5) return {};
  const params = {};
  if (typeof temperature === 'number') params.temperature = temperature;
  if (typeof top_p === 'number') params.top_p = top_p;
  return params;
};

// Prefer JSON-mode responses when available. We request a JSON object and
// (when needed) wrap arrays inside an object key.
const jsonResponseFormatParam = () => ({ response_format: { type: 'json_object' } });

const getMessageText = (response) => {
  const choice = response?.choices?.[0];
  const content = choice?.message?.content;
  if (typeof content === 'string') return content;
  if (Array.isArray(content)) {
    return content
      .map((p) => {
        if (typeof p === 'string') return p;
        const text = p?.text;
        if (typeof text === 'string') return text;
        if (text && typeof text === 'object' && typeof text.value === 'string') return text.value;
        if (typeof p?.content === 'string') return p.content;
        if (p?.content && typeof p.content === 'object' && typeof p.content.value === 'string') return p.content.value;
        return '';
      })
      .join('')
      .trim();
  }
  if (typeof response?.output_text === 'string') return response.output_text;
  return '';
};

const sanitizeCaption = (text) => {
  if (!text) return '';
  const cleaned = String(text)
    .replace(/[#@][\w-]+/g, '') // remove hashtags/handles
    .replace(/\s+/g, ' ')
    .trim();
  // Keep captions short: 1 sentence, no line breaks, conservative length cap.
  const firstSentence = cleaned.split(/(?<=[.!?])\s+/).filter(Boolean).slice(0, 1).join(' ');
  const finalText = (firstSentence || cleaned).trim();
  const words = finalText.split(' ').filter(Boolean);
  const capped = words.slice(0, 14).join(' ');
  return capped.slice(0, 100).trim();
};

/**
 * Generate music parameters (and a lightweight vibe) directly from images.
 * Used by Music Match mode to avoid full scoring + carousel logic.
 */
const generateMusicParamsFromImages = async (images, options = {}) => {
  const subset = Array.isArray(images) ? images.slice(0, 5) : [];
  if (!subset.length) {
    return {
      vibe: { primary: 'Creative', secondary: 'Chill', keywords: [] },
      musicParams: { genres: ['pop', 'indie'], mood: 'chill', energy: 0.5, tempo: 'medium' }
    };
  }

  const imageContents = subset.map((img) => ({
    type: 'image_url',
    image_url: {
      url: `data:${img.mimeType || 'image/jpeg'};base64,${img.base64}`,
      detail: 'low'
    }
  }));

  const requestStyle = (options.musicStyle || '').toString().trim();
  const requestText = (options.musicText || '').toString().trim();

  const response = await openai.chat.completions.create({
	      model: MODEL,
	      messages: [
      {
        role: 'system',
        content: `You are a music supervisor for short-form social media.
Return ONLY valid JSON (no markdown) matching this schema:
{
  "vibe": { "primary": "string", "secondary": "string", "keywords": ["string","string","string","string","string"] },
  "musicParams": { "genres": ["string"], "mood": "string", "energy": 0.0, "tempo": "slow|medium|fast" }
}

Rules:
- Choose Spotify genre seeds where possible (kebab-case like "lo-fi", "indie-pop").
- Keep "mood" short (2-4 words).
- energy must be 0..1.
- If a user requested a style, bias toward it but still fit the images.
- Do NOT include hashtags, links, or extra keys.`
      },
      {
        role: 'user',
        content: [
          {
            type: 'text',
            text: `Suggest background music for these images.\nUser requested style: ${requestStyle || 'auto'}\nUser custom text (if any): ${requestText || 'none'}`
          },
          ...imageContents
        ]
      }
    ],
    ...jsonResponseFormatParam(),
    ...tokenLimitParam(600),
    ...samplingParams({ temperature: 0.7 })
  });

  const parsed = (() => {
    try {
      const clean = getMessageText(response).replace(/```json\n?|\n?```/g, '').trim();
      return JSON.parse(clean);
    } catch {
      return null;
    }
  })();

  if (!parsed?.musicParams) {
    return {
      vibe: { primary: 'Creative', secondary: 'Chill', keywords: [] },
      musicParams: { genres: ['pop', 'indie'], mood: 'chill', energy: 0.5, tempo: 'medium' }
    };
  }

  return {
    vibe: parsed.vibe || { primary: 'Creative', secondary: 'Chill', keywords: [] },
    musicParams: parsed.musicParams
  };
};

/**
 * OpenAI Service for CREATO
 * Handles all AI-powered image analysis and content generation
 */

/**
 * Analyze a batch of images and return scores
 * @param {Array} images - Array of { index, base64 } objects
 * @param {number} batchNumber - Current batch number for logging
 * @param {number} totalBatches - Total number of batches
 * @returns {Array} Array of { index, score, analysis, tags, reasoning }
 */
const analyzeImageBatch = async (images, batchNumber, totalBatches) => {
  console.log(`\n[OpenAI] 📷 Processing Batch ${batchNumber}/${totalBatches} (${images.length} images)...`);
  
  try {
    const isGpt5 = String(MODEL).trim().toLowerCase().startsWith('gpt-5');
    // Build the message content with images
    const imageContents = images.map((img, i) => ({
      type: 'image_url',
      image_url: {
        url: `data:${img.mimeType || 'image/jpeg'};base64,${img.base64}`,
        detail: 'low' // Use low detail for faster processing and lower cost
      }
    }));
    
    const response = await openai.chat.completions.create({
      model: MODEL,
      messages: [
        {
          role: 'system',
	          content: `You are an expert photo curator and social media aesthetic analyst. Your job is to evaluate photos for Instagram/social media appeal.

For each image, analyze:
1. **Lighting** (0-100): Quality, natural vs artificial, shadows, exposure
2. **Composition** (0-100): Rule of thirds, framing, balance, leading lines
3. **Social Appeal** (0-100): How engaging/scroll-stopping for social media
4. **Color Harmony** (0-100): Color balance, vibrancy, palette cohesion
5. **Subject Clarity** (0-100): Clear subject, focus, storytelling potential

Extra social-ready rules (important):
- If there are people, evaluate face quality: eyes open, flattering expression, no awkward blink, sharp focus on faces.
- Penalize obvious blur, motion blur, or out-of-focus faces.
- Penalize duplicates or near-duplicates (same scene/frame) so we don't pick multiple extremely similar photos.

	Return your analysis as valid JSON. Be critical but fair - not every photo is Instagram-worthy.`
	        },
	        {
	          role: 'user',
	          content: [
	            {
	              type: 'text',
	              text: `Analyze these ${images.length} images. For each one, provide:
- index: The image position (0 to ${images.length - 1})
- score: Overall aesthetic score (0-100, weighted average of all factors)
- analysis: Object with lighting, composition, socialAppeal, colorHarmony, subjectClarity scores
- tags: Array of 3-5 descriptive tags (e.g., "sunset", "portrait", "urban", "moody")
- reasoning: Brief explanation of the score (1-2 sentences)

	Return ONLY a valid JSON object (no markdown) with this schema:
	{
	  "results": [ ... ]
	}

	Example format:
	{
	  "results": [
	    {
	      "index": 0,
	      "score": 78,
	      "analysis": {"lighting": 80, "composition": 75, "socialAppeal": 82, "colorHarmony": 70, "subjectClarity": 85},
	      "tags": ["portrait", "natural light", "candid"],
	      "reasoning": "Great natural lighting and authentic expression, but composition could be tighter."
	    }
	  ]
	}`
	            },
	            ...imageContents
	          ]
	        }
	      ],
	      ...jsonResponseFormatParam(),
	      ...tokenLimitParam(2000),
	      ...samplingParams({ temperature: 0.3 }) // Lower temperature for more consistent scoring
	    });
	    
	    const content = getMessageText(response);
	    console.log(`[OpenAI] ✅ Batch ${batchNumber} response received`);
    
    // Parse the JSON response
	    let results;
	    try {
	      if (!content || !content.trim()) throw new Error('Empty model response');
	      // Remove any markdown code blocks if present
	      const cleanContent = content.replace(/```json\n?|\n?```/g, '').trim();
	      const parsed = JSON.parse(cleanContent);
	      results = Array.isArray(parsed) ? parsed : (parsed?.results || []);
	    } catch (parseError) {
      // One retry for GPT-5 when the model returns empty or truncated output.
      if (isGpt5) {
        try {
          console.log(`[OpenAI] 🔁 Retrying batch ${batchNumber} with compact prompt...`);
          const retry = await openai.chat.completions.create({
            model: MODEL,
            messages: [
              {
                role: 'system',
                content:
                  'Return ONLY valid JSON. No markdown. No extra keys. Be concise.'
              },
              {
                role: 'user',
                content: [
                  { type: 'text', text: `Score each image for social media appeal. JSON schema: {"results":[{"index":0,"score":0,"analysis":{"lighting":0,"composition":0,"socialAppeal":0,"colorHarmony":0,"subjectClarity":0},"tags":["tag"],"reasoning":"short"}]}` },
                  ...imageContents
                ]
              }
            ],
            ...jsonResponseFormatParam(),
            ...tokenLimitParam(1400)
          });

          const retryText = getMessageText(retry);
          const clean = String(retryText || '').replace(/```json\n?|\n?```/g, '').trim();
          const parsed = JSON.parse(clean);
          results = Array.isArray(parsed) ? parsed : (parsed?.results || []);
        } catch (retryError) {
          // fall through to default scores
        }
      }

      if (Array.isArray(results) && results.length > 0) {
        // continue
      } else {
      console.error(`[OpenAI] ⚠️ JSON parse error in batch ${batchNumber}:`, parseError.message);
      console.error('[OpenAI] Raw content:', content.substring(0, 500));
      
      // Return default scores if parsing fails
      results = images.map((img, i) => ({
        index: i,
        score: 50,
        analysis: { lighting: 50, composition: 50, socialAppeal: 50, colorHarmony: 50, subjectClarity: 50 },
        tags: ['unanalyzed'],
        reasoning: 'Analysis parsing failed, default score assigned.'
      }));
      }
    }
    
    // Map back to original indices
    return results.map((result, i) => ({
      ...result,
      originalIndex: images[result.index]?.originalIndex ?? images[i]?.originalIndex ?? i
    }));
    
  } catch (error) {
    console.error(`[OpenAI] ❌ Error in batch ${batchNumber}:`, error.message);
    
    // Return error scores but don't fail the whole process
    return images.map((img, i) => ({
      originalIndex: img.originalIndex,
      index: i,
      score: 0,
      analysis: { lighting: 0, composition: 0, socialAppeal: 0, colorHarmony: 0, subjectClarity: 0 },
      tags: ['error'],
      reasoning: `Analysis failed: ${error.message}`,
      error: true
    }));
  }
};

/**
 * Generate vibe, captions, and music parameters from top images
 * @param {Array} topImages - Array of selected top images with their analysis
 * @returns {Object} { vibe, caption, hashtags, musicParams }
 */
const generateVibeAndCaptions = async (topImages, language = 'en') => {
  console.log(`\n[OpenAI] 🎨 Generating vibe and caption for ${topImages.length} selected images...`);
  
  try {
    // Collect all tags from images
    const allTags = topImages.flatMap(img => img.tags || []);
    const tagSummary = [...new Set(allTags)].slice(0, 15).join(', ');
    
    const lang = String(language || 'en').trim().toLowerCase();
    const languageName = lang.startsWith('tr') ? 'Turkish' : 'English';

    const response = await openai.chat.completions.create({
      model: MODEL,
      messages: [
        {
          role: 'system',
          content: `You are a creative social media content strategist for Instagram.

Your task is to:
1. Determine the overall VIBE/MOOD of the photo collection
2. Generate ONE perfect, punchy Instagram caption (1 short sentence, <=14 words)
3. Suggest music search parameters that match the vibe

Rules for the caption:
- Absolutely NO hashtags or @mentions in the caption text
- Keep it concise (no lists, no line breaks, no links)
- Emojis are allowed sparingly if they fit the mood
- Write the caption in ${languageName}.`
        },
        {
          role: 'user',
          content: `Based on these analyzed images:

Image Tags: ${tagSummary}
Number of Images: ${topImages.length}
Average Score: ${Math.round(topImages.reduce((a, b) => a + b.score, 0) / topImages.length)}
Top Image Tags: ${topImages.slice(0, 3).map(img => img.tags?.join(', ')).join(' | ')}

Generate:
1. VIBE: Primary mood, secondary mood, and 5 keyword descriptors
2. CAPTION: One SHORT caption (1 sentence max, <=14 words), no hashtags or @mentions anywhere
3. HASHTAGS: Return an empty array or simple keywords (no # symbol); never embed in caption
4. MUSIC PARAMS: Genres (Spotify genre seeds), mood descriptor, energy level (0-1), tempo preference

Return ONLY valid JSON:
{
  "vibe": {
    "primary": "Adventurous",
    "secondary": "Nostalgic", 
    "keywords": ["wanderlust", "golden hour", "freedom", "exploration", "memories"]
  },
  "caption": "Chasing sunsets and making memories ✨",
  "hashtags": [],
  "musicParams": {
    "genres": ["indie-pop", "chill", "acoustic"],
    "mood": "uplifting nostalgic",
    "energy": 0.6,
    "tempo": "medium"
  }
}`
        }
	      ],
	      ...jsonResponseFormatParam(),
	      ...tokenLimitParam(1000),
	      ...samplingParams({ temperature: 0.8 }) // Higher temperature for creative output
	    });
	    
	    const content = getMessageText(response);
	    console.log('[OpenAI] ✅ Vibe and caption generated');
    
    // Parse response
    let result;
    try {
      const cleanContent = content.replace(/```json\n?|\n?```/g, '').trim();
      result = JSON.parse(cleanContent);
    } catch (parseError) {
      console.error('[OpenAI] ⚠️ Failed to parse vibe response:', parseError.message);
      // Return defaults
      result = {
        vibe: {
          primary: 'Creative',
          secondary: 'Inspiring',
          keywords: allTags.slice(0, 5)
        },
        caption: 'Moments worth sharing ✨',
        hashtags: ['photography', 'photooftheday', 'instagood', 'picoftheday', 'beautiful'],
        musicParams: {
          genres: ['pop', 'indie'],
          mood: 'upbeat',
          energy: 0.5,
          tempo: 'medium'
        }
      };
    }
    
    // Normalize: ensure caption is a single string
    if (typeof result.caption !== 'string') {
      result.caption = result.captions?.short || result.captions?.medium || 'Captured moments ✨';
    }

    result.caption = sanitizeCaption(result.caption);
    result.hashtags = [];
    
    return result;
    
  } catch (error) {
    console.error('[OpenAI] ❌ Error generating vibe:', error.message);
    throw error;
  }
};

/**
 * Suggest optimal carousel order for storytelling
 * @param {Array} images - Selected images with analysis
 * @returns {Object} { order, rationale }
 */
const suggestCarouselOrder = async (images) => {
  console.log(`\n[OpenAI] 📖 Suggesting carousel order for ${images.length} images...`);
  
  if (images.length <= 2) {
    return {
      order: images.map((_, i) => i),
      rationale: 'With 2 or fewer images, the original order is optimal.'
    };
  }

  // Avoid extra OpenAI call for GPT-5 models to reduce failures/noise; a default order works well enough.
  if (String(MODEL).trim().toLowerCase().startsWith('gpt-5')) {
    return {
      order: images.map((_, i) => i),
      rationale: 'Default order.'
    };
  }
  
  try {
    // Create a summary of each image for ordering
    const imageSummaries = images.map((img, i) => 
      `Image ${i}: Score ${img.score}, Tags: ${(img.tags || []).join(', ')}`
    ).join('\n');
    
    const response = await openai.chat.completions.create({
      model: MODEL,
      messages: [
        {
          role: 'system',
          content: `You are an expert in visual storytelling and Instagram carousel optimization.

For carousels, the best practices are:
1. HOOK: Start with the most eye-catching image to stop scrolling
2. STORY: Build a visual narrative through the middle
3. CLIMAX/CTA: End with a strong image or a call-to-action worthy shot

Consider: visual flow, color transitions, subject variety, and emotional arc.`
        },
        {
          role: 'user',
          content: `Suggest the optimal order for this ${images.length}-image carousel:

${imageSummaries}

Return JSON only:
{
  "order": [0, 2, 1, 3, ...],
  "rationale": "Start with image 0 for its strong... then flow to..."
}`
        }
	      ],
	      ...jsonResponseFormatParam(),
	      ...tokenLimitParam(900),
	      ...samplingParams({ temperature: 0.5 })
	    });
	    
	    const content = getMessageText(response);
	    const cleanContent = content.replace(/```json\n?|\n?```/g, '').trim();
	    const result = JSON.parse(cleanContent);
    
    console.log('[OpenAI] ✅ Carousel order suggested');
    return result;
    
  } catch (error) {
    console.error('[OpenAI] ⚠️ Error suggesting order:', error.message);
    // Return default order (by score)
    return {
      order: images.map((_, i) => i),
      rationale: 'Default order by score ranking.'
    };
  }
};

/**
 * Main batch processing function
 * Handles chunking, parallel processing, and aggregation
 * @param {Array} images - Array of { base64, mimeType } objects
 * @param {number} selectTop - Number of top images to select
 * @returns {Object} Complete analysis result
 */

const processImageBatch = async (images, selectTop = 10, options = {}) => {
  const startTime = Date.now();
  const errors = [];

  const shuffleSeed = Number.isFinite(options.shuffleSeed) ? options.shuffleSeed : null;
  const isShuffle = Boolean(options.isShuffle);
  const excludeOriginalIndexes = Array.isArray(options.excludeOriginalIndexes)
    ? options.excludeOriginalIndexes.filter(n => Number.isInteger(n))
    : [];

  // --- seeded RNG for deterministic "shuffle" (Mulberry32) ---
  const mulberry32 = (a) => {
    let t = a >>> 0;
    return () => {
      t += 0x6D2B79F5;
      let x = Math.imul(t ^ (t >>> 15), 1 | t);
      x ^= x + Math.imul(x ^ (x >>> 7), 61 | x);
      return ((x ^ (x >>> 14)) >>> 0) / 4294967296;
    };
  };

  const rng = shuffleSeed === null ? Math.random : mulberry32(shuffleSeed);

  const seededShuffle = (arr) => {
    const a = [...arr];
    for (let i = a.length - 1; i > 0; i--) {
      const j = Math.floor(rng() * (i + 1));
      [a[i], a[j]] = [a[j], a[i]];
    }
    return a;
  };

  const sameSet = (A, B) => {
    const a = A.map(x => x.originalIndex).slice().sort((x,y)=>x-y).join(',');
    const b = B.map(x => x.originalIndex).slice().sort((x,y)=>x-y).join(',');
    return a === b;
  };

  const ensureThreeDistinctSingles = (sorted, actualSelectTop) => {
    // Only relevant when actualSelectTop === 1 and we have enough photos
    if (actualSelectTop !== 1) return null;
    const ids = sorted.map(s => s.originalIndex);
    const unique = [...new Set(ids)];
    if (unique.length < 3) return null;

    const a = sorted.find(s => s.originalIndex === unique[0]);
    const b = sorted.find(s => s.originalIndex === unique[1]);
    const c = sorted.find(s => s.originalIndex === unique[2]);
    return {
      perfectMatch: [a],
      creativeMix: [b],
      storySequence: [c],
    };
  };

  const summarizeSet = (set) => {
    const tags = set.flatMap(i => i.tags || []);
    const uniqTags = [...new Set(tags)].slice(0, 12);
    const avgScore = set.length ? Math.round(set.reduce((s, x) => s + (x.score || 0), 0) / set.length) : 0;
    return { count: set.length, avgScore, tags: uniqTags };
  };

  const safeParseJson = (content) => {
    try {
      const clean = String(content || '').replace(/```json\n?|\n?```/g, '').trim();
      return JSON.parse(clean);
    } catch {
      return null;
    }
  };

  const parseHex64 = (hex) => {
    try {
      if (!hex) return null;
      return BigInt('0x' + String(hex).trim());
    } catch {
      return null;
    }
  };

  const popcount64 = (x) => {
    let v = x;
    let c = 0;
    while (v) {
      v &= (v - 1n);
      c++;
    }
    return c;
  };

  const hammingDistance64 = (a, b) => {
    if (a === null || b === null) return Number.MAX_SAFE_INTEGER;
    return popcount64(a ^ b);
  };

  const dedupeNearDuplicates = (sorted, threshold = 6) => {
    const kept = [];
    const keptFp = [];
    for (const img of sorted) {
      const fp = parseHex64(img.fingerprint);
      if (fp === null) {
        kept.push(img);
        keptFp.push(null);
        continue;
      }
      const isDup = keptFp.some((k) => k !== null && hammingDistance64(k, fp) <= threshold);
      if (!isDup) {
        kept.push(img);
        keptFp.push(fp);
      }
    }
    return kept;
  };

  const generateVariationCaptionsAndMusic = async ({ perfectMatch, creativeMix, storySequence }, fallbackCaption) => {
    try {
      const lang = String(options.language || 'en').trim().toLowerCase();
      const languageName = lang.startsWith('tr') ? 'Turkish' : 'English';

      const payload = {
        title: options.title || null,
        mode: options.mode || null,
        shuffleSeed,
        language: languageName,
        sets: {
          perfectMatch: summarizeSet(perfectMatch),
          creativeMix: summarizeSet(creativeMix),
          storySequence: summarizeSet(storySequence),
        }
      };

      const response = await openai.chat.completions.create({
        model: MODEL,
        messages: [
          {
            role: 'system',
            content:
`You are a social media creative director.
Return ONLY valid JSON (no markdown). No extra keys.

Goal: create 3 DISTINCT Instagram captions and 3-5 DISTINCT song suggestions PER variation.
Rules:
- Captions must be different from each other (no paraphrase clones).
- Captions must stay short (1 sentence, <=14 words) and contain NO hashtags or @mentions.
- Captions must be written in ${languageName}.
- Songs must not repeat across all variations. If you must, change to different songs.
- Output schema:

{
  "captionSets": {
    "perfectMatch": "string",
    "creativeMix": "string",
    "storySequence": "string"
  },
  "musicSuggestions": {
    "perfectMatch": [{"title":"string","artist":"string","searchQuery":"string"}],
    "creativeMix": [{"title":"string","artist":"string","searchQuery":"string"}],
    "storySequence": [{"title":"string","artist":"string","searchQuery":"string"}]
  }
}

Make captions match the tags & vibe. Music should fit the mood + tags.`
          },
          { role: 'user', content: JSON.stringify(payload) }
        ],
        ...jsonResponseFormatParam(),
        ...tokenLimitParam(1200),
        ...samplingParams({ temperature: 0.9 })
      });

      const parsed = safeParseJson(getMessageText(response));
      if (!parsed || !parsed.captionSets || !parsed.musicSuggestions) return null;

      // basic hardening / dedupe songs
      const seen = new Set();
      const dedupe = (arr) => (Array.isArray(arr) ? arr.filter(x => {
        const key = `${x?.title || ''}|${x?.artist || ''}`.toLowerCase().trim();
        if (!key || seen.has(key)) return false;
        seen.add(key);
        return true;
      }) : []);

      parsed.musicSuggestions = {
        perfectMatch: dedupe(parsed.musicSuggestions.perfectMatch).slice(0, 5),
        creativeMix: dedupe(parsed.musicSuggestions.creativeMix).slice(0, 5),
        storySequence: dedupe(parsed.musicSuggestions.storySequence).slice(0, 5),
      };

      parsed.captionSets = {
        perfectMatch: sanitizeCaption(parsed.captionSets.perfectMatch || fallbackCaption),
        creativeMix: sanitizeCaption(parsed.captionSets.creativeMix || fallbackCaption),
        storySequence: sanitizeCaption(parsed.captionSets.storySequence || fallbackCaption),
      };

      // Ensure captions are not identical after sanitization
      const seenCaptions = new Set();
      for (const k of ['perfectMatch', 'creativeMix', 'storySequence']) {
        let cap = parsed.captionSets[k] || '';
        const key = cap.toLowerCase();
        if (!cap) cap = sanitizeCaption(fallbackCaption || '');
        if (cap && seenCaptions.has(key)) {
          cap = sanitizeCaption(`${cap} Another angle.`);
        }
        parsed.captionSets[k] = cap;
        if (cap) seenCaptions.add(cap.toLowerCase());
      }

      // If any set ends up empty, keep at least 3 by allowing repeats within that set (rare)
      for (const k of ['perfectMatch', 'creativeMix', 'storySequence']) {
        if (!parsed.musicSuggestions[k] || parsed.musicSuggestions[k].length < 3) {
          parsed.musicSuggestions[k] = (parsed.musicSuggestions[k] || []).concat(
            [{ title: 'Chill Vibes', artist: 'Playlist', searchQuery: 'chill vibes' }]
          ).slice(0, 3);
        }
      }

      return parsed;
    } catch (e) {
      console.error('[OpenAI] ⚠️ Variation caption/music generation failed:', e.message);
      // fallback: generate 3 distinct captions (do NOT crash)
      const base = sanitizeCaption(fallbackCaption || 'Captured moments ✨');
      const alt1 = sanitizeCaption(base);
      const alt2 = sanitizeCaption(`${base} ✨`);
      const alt3 = sanitizeCaption(`${base} Another moment.`);
      return {
        captionSets: {
          perfectMatch: alt1,
          creativeMix: alt2,
          storySequence: alt3
        },
        musicSuggestions: null
      };
    }
  };

  try {
    console.log('\n' + '='.repeat(60));
    console.log(`[OpenAI] 🚀 Starting batch processing for ${images.length} images...`);
    console.log(`[OpenAI] Model: ${MODEL}, Batch size: ${BATCH_SIZE}`);
    if (shuffleSeed !== null) console.log(`[OpenAI] 🔀 Shuffle seed: ${shuffleSeed}`);
    if (excludeOriginalIndexes.length) console.log(`[OpenAI] 🚫 Excluding indexes: ${excludeOriginalIndexes.join(',')}`);
    console.log('='.repeat(60) + '\n');

    // Split images into batches
    const batches = [];
    for (let i = 0; i < images.length; i += BATCH_SIZE) {
      batches.push(images.slice(i, i + BATCH_SIZE));
    }

    // Process each batch
    let allResults = [];
    for (let batchIndex = 0; batchIndex < batches.length; batchIndex++) {
      const batch = batches[batchIndex];
      const batchNumber = batchIndex + 1;
      console.log(`[OpenAI] 📦 Processing batch ${batchNumber}/${batches.length} (${batch.length} images)...`);

      try {
        const batchResults = await analyzeImageBatch(batch, batchNumber, batches.length);
        // Keep originalIndex mapping from analyzeImageBatch (required for shuffle/excludes)
        batchResults.forEach((result) => {
          if (result && typeof result === 'object') {
            delete result.index;
          }
        });
        allResults = allResults.concat(batchResults);
      } catch (batchError) {
        console.error(`[OpenAI] ❌ Batch ${batchNumber} failed:`, batchError.message);
        errors.push({ batch: batchNumber, message: batchError.message, timestamp: new Date() });
        // Fill defaults for this batch
        const fallback = batch.map((_, i) => ({
          originalIndex: batch[i]?.originalIndex ?? ((batchIndex * BATCH_SIZE) + i),
          score: 50,
          analysis: { lighting: 50, composition: 50, socialAppeal: 50, colorHarmony: 50, subjectClarity: 50 },
          tags: ['unanalyzed'],
          reasoning: 'Batch failed; default analysis applied.'
        }));
        allResults = allResults.concat(fallback);
      }
    }

    // Sort results by score (desc)
    allResults.sort((a, b) => (b.score || 0) - (a.score || 0));

    // Attach fingerprints from input images (computed during preprocessing).
    const fpByIndex = new Map();
    for (const img of images) {
      if (img && typeof img.originalIndex === 'number') {
        fpByIndex.set(img.originalIndex, img.fingerprint || null);
      }
    }
    allResults = allResults.map((r) => ({ ...r, fingerprint: fpByIndex.get(r.originalIndex) || null }));

    // For shuffle: push excluded items to the end (still fill up to selectTop).
    let preferredForSets = excludeOriginalIndexes.length
      ? allResults.filter(r => !excludeOriginalIndexes.includes(r.originalIndex))
      : allResults;
    let excludedForSets = excludeOriginalIndexes.length
      ? allResults.filter(r => excludeOriginalIndexes.includes(r.originalIndex))
      : [];

    // Remove near-duplicates so a single post doesn't include multiple extremely similar photos.
    // Keep the highest-scoring representative.
    preferredForSets = dedupeNearDuplicates(preferredForSets, 6);
    excludedForSets = dedupeNearDuplicates(excludedForSets, 6);
    const poolForSets = (isShuffle && excludeOriginalIndexes.length)
      ? dedupeNearDuplicates(preferredForSets.concat(excludedForSets), 6)
      : dedupeNearDuplicates(allResults, 6);

    const actualSelectTop = Math.min(selectTop, poolForSets.length);

    // --- Build 3 variation sets ---
    let perfectMatch = poolForSets.slice(0, actualSelectTop);

    // Creative mix: top 60% + some mid-range
    let creativeMix = [];
    const topCount = Math.max(1, Math.ceil(actualSelectTop * 0.6));
    const midCount = Math.max(0, actualSelectTop - topCount);

    creativeMix.push(...poolForSets.slice(0, topCount));

    if (midCount > 0) {
      const midStart = Math.min(poolForSets.length - 1, topCount);
      const midEnd = Math.min(poolForSets.length, midStart + Math.max(10, actualSelectTop * 3));
      const midPool = poolForSets.slice(midStart, midEnd).filter(img =>
        !creativeMix.some(c => c.originalIndex === img.originalIndex)
      );
      creativeMix.push(...seededShuffle(midPool).slice(0, midCount));
    }

    // If selectTop == 1, force creativeMix to be a different photo if possible
    if (actualSelectTop === 1) {
      const alt = poolForSets.find(img => img.originalIndex !== perfectMatch[0]?.originalIndex);
      if (alt) creativeMix = [alt];
      else creativeMix = [...perfectMatch];
    } else {
      creativeMix = seededShuffle(creativeMix).slice(0, actualSelectTop);
    }

    // Story sequence: good images in original order (avoid duplicating perfectMatch if possible)
    const goodImages = poolForSets
      .filter(img => (img.score || 0) >= 50)
      .slice()
      .sort((a, b) => a.originalIndex - b.originalIndex);

    let storySequence = goodImages.filter(img =>
      !perfectMatch.some(p => p.originalIndex === img.originalIndex)
    ).slice(0, actualSelectTop);

    if (storySequence.length < actualSelectTop) {
      const remaining = poolForSets.filter(img =>
        !storySequence.some(s => s.originalIndex === img.originalIndex)
      ).slice(0, actualSelectTop - storySequence.length);
      storySequence = storySequence.concat(remaining);
    }

    // Final uniqueness enforcement for the worst case: selectTop=1
    const distinctSingles = ensureThreeDistinctSingles(poolForSets, actualSelectTop);
    if (distinctSingles) {
      perfectMatch = distinctSingles.perfectMatch;
      creativeMix = distinctSingles.creativeMix;
      storySequence = distinctSingles.storySequence;
    } else {
      // If any sets are identical and we have more candidates, swap one element
      const candidates = poolForSets;
      const used = new Set(perfectMatch.map(x=>x.originalIndex));
      if (sameSet(perfectMatch, creativeMix)) {
        const replacement = candidates.find(x => !used.has(x.originalIndex));
        if (replacement) creativeMix = [replacement, ...creativeMix].slice(0, actualSelectTop);
      }
      used.add(...creativeMix.map(x=>x.originalIndex));
      if (sameSet(perfectMatch, storySequence) || sameSet(creativeMix, storySequence)) {
        const replacement = candidates.find(x => !used.has(x.originalIndex));
        if (replacement) storySequence = [replacement, ...storySequence].slice(0, actualSelectTop);
      }
    }

    console.log(`[OpenAI] 📸 Perfect Match: ${perfectMatch.length} images`);
    console.log(`[OpenAI] 🎨 Creative Mix: ${creativeMix.length} images`);
    console.log(`[OpenAI] 📖 Story Sequence: ${storySequence.length} images`);

    // Primary selection = perfect match
    const topImages = perfectMatch;

    // Vibe + base caption
    const vibeResult = await generateVibeAndCaptions(topImages, options.language);

    // Carousel order for primary selection
    const carouselOrder = await suggestCarouselOrder(topImages);

    // NEW: variation-specific captions + music suggestions
    const variationPack = await generateVariationCaptionsAndMusic(
      { perfectMatch, creativeMix, storySequence },
      vibeResult?.bestCaption || vibeResult?.caption || ''
    );

    const processingTime = Date.now() - startTime;

    return {
      allScores: allResults,
      selectedImages: topImages,
      imageSets: {
        perfectMatch: perfectMatch.map(img => ({
          originalIndex: img.originalIndex,
          score: img.score,
          tags: img.tags,
          reasoning: img.reasoning
        })),
        creativeMix: creativeMix.map(img => ({
          originalIndex: img.originalIndex,
          score: img.score,
          tags: img.tags,
          reasoning: img.reasoning
        })),
        storySequence: storySequence.map(img => ({
          originalIndex: img.originalIndex,
          score: img.score,
          tags: img.tags,
          reasoning: img.reasoning
        }))
      },
      // keep old fields for backward compatibility
      vibe: vibeResult.vibe,
      caption: vibeResult.bestCaption || vibeResult.caption,
      bestCaption: vibeResult.bestCaption || vibeResult.caption,
      hashtags: vibeResult.hashtags || [],
      musicParams: vibeResult.musicParams || null,

      // NEW fields for client variety
      captionSets: variationPack?.captionSets || null,
      musicSuggestions: variationPack?.musicSuggestions || null,

      carouselOrder,
      processingDetails: {
        processingTimeMs: processingTime,
        batchCount: batches.length,
        modelUsed: MODEL,
        errors
      }
    };
  } catch (error) {
    console.error('[OpenAI] ❌ FATAL processing error:', error);
    throw error;
  }
};


module.exports = {
  analyzeImageBatch,
  generateVibeAndCaptions,
  suggestCarouselOrder,
  processImageBatch,
  generateMusicParamsFromImages,
  BATCH_SIZE
};
