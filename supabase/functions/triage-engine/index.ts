interface DenoRuntime {
  env: { get(key: string): string | undefined };
  serve(handler: (req: Request) => Response | Promise<Response>): void;
}

const denoRuntime = (globalThis as unknown as { Deno: DenoRuntime }).Deno;

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-supabase-api-version, x-region",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const MAX_BODY_BYTES = 4 * 1024 * 1024;
const MAX_TEXT_BODY_BYTES = 65536;
const TOTAL_LLM_BUDGET_MS = 9500;
const PER_PROVIDER_CAP_MS = 6000;
const WORD_CONTENT_REGEX = /[\p{L}\p{N}]/u;

const CANONICAL_LANGUAGES = new Map(
  [
    "Hindi",
    "Bengali",
    "Assamese",
    "English",
    "Hinglish",
    "Marathi",
    "Tamil",
    "Telugu",
    "Kannada",
    "Malayalam",
    "Gujarati",
    "Punjabi",
    "Odia",
    "Urdu",
    "Other",
  ].map((v) => [v.toLowerCase(), v]),
);

const CANONICAL_CATEGORIES = new Map(
  [
    "Water",
    "Electricity",
    "Sanitation",
    "Security",
    "Lift & Common Area",
    "Roads & Drainage",
    "Other",
  ].map((v) => [v.toLowerCase(), v]),
);

const CANONICAL_URGENCIES = new Map(
  ["Low", "Medium", "High", "Critical"].map((v) => [v.toLowerCase(), v]),
);

const GENERIC_LOCATIONS = new Set(["general", "general premises", "unknown"]);
const PLACEHOLDER_STRINGS = new Set(["null", "undefined", "n/a", "na", "none"]);

const DEDUP_STOPWORDS = new Set([
  "the", "and", "for", "with", "from", "this", "that", "there", "here", "near",
  "since", "have", "has", "had", "not", "are", "was", "were", "very", "please",
  "issue", "problem", "reported", "report", "via", "general", "premises",
  "working", "morning", "evening", "night", "today", "yesterday", "days", "day",
  "hai", "nahi", "raha", "rahi", "bahut", "ho", "kar", "par", "mein", "baje",
]);

const UPPER_UNIT_REGEX =
  /\b(?:(?:Block|Tower|Wing|Phase|BLOCK|TOWER|WING|PHASE)[\s-]+[A-Z]|[A-Z]-(?:Block|Tower|Wing|BLOCK|TOWER|WING))\b/;

const PRIMARY_LOCATION_REGEX =
  /\b(?:block(?:(?:\s+(?:no\.?|number)\s*#?\s*|[\s-]+)(?:\d{1,3}-?[a-z]?|[a-z]\d{1,3}|ii|iii|iv)|-[a-z]|\s+[b-hj-z]|\s+a(?=\s+(?:ki|ke|ka|me|mein|par|er|flat|\d+|floor|ground|meter)\b|\s*[,.;:!?-]|$))|(?:tower|wing|phase)(?:(?:\s+(?:no\.?|number)\s*#?\s*|[\s-]+)(?:\d{1,3}-?[a-z]?|[a-z]\d{1,3}|ii|iii|iv)|-[a-z]|\s+[b-hj-z]|\s+a(?=\s+(?:lift|elevator|floor|ground|\d+|flat|meter|lobby|corridor|tank|pipe|gate|stair|parking|ki|ke|ka|me|mein|par|er)\b|\s*[,.;:!?-]|$))|(?:gate|ward|sector)(?:\s+(?:no\.?|number)\s*#?\s*|[\s#-]+)\d{1,3}[a-z]?|flat(?:\s+(?:no\.?|number)\s*#?\s*|[\s#-]+)(?:[a-z]{0,2}-?\d{1,4}[a-z]?|\d{1,4}-?[a-z]{1,2}))\b/i;

const FLOOR_LOCATION_REGEX =
  /\b(?:floor(?:\s+(?:no\.?|number)\s*#?\s*|[\s#-]+)\d{1,3}|(?:\d{1,2}(?:st|nd|rd|th)|ground)\s+floor)\b/i;

const MARATHI_REGEX = /(?:^|[^\p{L}\p{M}\p{N}])(?:आहे(?:त)?|नाही(?:त)?|पाणी|पाण्यात|येत|झाला|झाली|झाले|वीज|खड्डे|गटार(?:ा|े)?|अडक(?:ला|ली|ले)?)(?=$|[^\p{L}\p{M}\p{N}])/u;
const ASSAMESE_REGEX = /(?:[ৰৱ]|(?:^|[^\p{L}\p{M}\p{N}])(?:পানী|বিজুলী|ডাঙৰ|আছে|নাই|হৈছে|অহা\s+নাই)(?=$|[^\p{L}\p{M}\p{N}]))/u;
const ELEC_CRIT_REGEX = /(?:\b(?:spark|sparks|shock|short\s+circuit|fire|live\s+wire|electrocution)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:तार(?:ें|ों)?|आग|शॉर्ट\s*सर्किट|झटका|करंट\s+(?:लग(?:ा|ी|े|ता|ती|ते|ना)?|मार(?:ा|ी|ता|ती|ते)?|फैल(?:ा|ी|े|ता|ती)?|आ\s+रह(?:ा|ी|े))|আগুন|শর্ট\s*সার্কিট|শক|জুই)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:மின்சார\s*கசிவு|தீப்பொறி|షార్ట్\s*సర్క్యూట్|మంట|కరెంట్\s*షాక్|ಶಾರ್ಟ್\s*ಸರ್ಕ್ಯೂಟ್|ಬೆಂಕಿ|ഷോർട്ട്\s*സർക്യൂട്ട്|തീപിടി|શોર્ટ\s*સર્કિટ|આગ|ਸ਼ਾਰਟ\s*ਸਰਕਟ|ਅੱਗ|ସର୍ଟ\s*ସର୍କିଟ|ନିଆଁ|شارٹ\s*سرکٹ|آگ|کرنٹ\s*لگ))/iu;
const DRAIN_REGEX = /(?:\b(?:drain|drainage|sewage|sewer|clog|clogged|manhole)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:नाली|नालियां|नालियाँ|गटार(?:ा|े)?|নর্দমা(?:র|য়)?|নলা)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:கழிவுநீர்|சாக்கடை|డ్రైనేజీ|మురుగు|ಚರಂಡಿ|ഓട|ഡ്രെയിനേജ്|ગટર|ਨਾਲੀ|ਸੀਵਰੇਜ|ଡ୍ରେନ|ନାଳ|نالی|سیوریج))/iu;
const DRAIN_SEV_REGEX = /(?:\b(?:overflow|overflowing|flood|flooded|flooding|jam|jammed|blocked)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:ओवरफ्लो|उफन(?:ता|ती|ते)?|जाम|भरा(?:व)?|भर\s+(?:गया|गई|गए|रहा|रही|रहे)|तुंब(?:ले|ली|ला)?|উপচে|জমে|বন্ধ)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:நிரம்பி|அடைப்பு|పొంగి|బ్లాక్|ತುಂಬಿ|നിറഞ്ഞ|ઉભરાય|ਜਾਮ|ଜାମ|بند|اوور\s*فلو))/iu;
const WATER_REGEX = /(?:\b(?:water|paani|pani|pipe|pipeline|leak|leakage|leaking|tank|tap|borewell)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:जल|पानी|पाणी|पाण्यात|पाइप(?:लाइन)?|नल|नळ|জল(?:ের|ে)?|পাইপ(?:লাইন)?|পানী)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:தண்ணீர்|குழாய்|నీరు|నీళ్లు|పైపు|ನೀರು|ಪೈಪ್|വെള്ളം|പൈപ്പ്|પાણી|પાઇપ|ਪਾਣੀ|ਪਾਈਪ|ପାଣି|ପାଇପ|پانی|پائپ))/iu;
const WATER_SEV_REGEX = /(?:\b(?:burst|flood|flooded|flooding|major|no\s+water|bandh|band\s+(?:hai|ho))\b|(?:^|[^\p{L}\p{M}\p{N}])(?:फट(?:ा|ी|े|ना)?|फूट(?:ा|ी|े|ना)?|फुट(?:ला|ली|ले)?|बह(?:ता|ती|ते|ने)?|(?:पानी|जल)\s+(?:बिल्कुल\s+)?नहीं|पाणी\s+येत\s+नाही|बंद\s+(?:आहे|है|हो)|फाट(?:ल|ला|ली)?|ফাট(?:া|ে|ল)?|ফেটে|জল\s+(?:নেই|বন্ধ|আসছে\s+না)|পানী\s+(?:নাই|অহা\s+নাই))(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:உடைந்து|வரவில்லை|పగిలి|రావడం\s*లేదు|ಒಡೆದು|ಬರುತ್ತಿಲ್ಲ|പൊട്ടി|വരുന്നില്ല|ફાટી|આવતું\s*નથી|ਫਟ|ਨਹੀਂ\s*ਆ|ଫାଟି|ଆସୁନାହିଁ|پھٹ|نہیں\s*آ\s*رہا))/iu;
const ELEC_REGEX = /(?:\b(?:light|lights|streetlight|streetlights|power|bijli|blackout|voltage|transformer)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:बिजली|वीज|लाईट|लाइट|स्ट्रीटलाइट|करंट|আলো(?:টা|গুলো|র)?|স্ট্রিটলাইট|কারেন্ট|বিজুলী)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:மின்சாரம்|விளக்கு|కరెంట్|లైట్|విద్యుత్|ವಿದ್ಯುತ್|ಲೈಟ್|വൈദ്യുതി|ലൈറ്റ്|વીજળી|લાઇટ|ਬਿਜਲੀ|ਲਾਈਟ|ବିଜୁଳି|ଲାଇଟ|بجلی|لائٹ))/iu;
const LIFT_REGEX = /(?:\b(?:lift|elevator|staircase|stairs|lobby|corridor|intercom)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:लिफ्ट|লিফট(?:টা|ের)?)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:லிப்ட்|மின்தூக்கி|లిఫ్ట్|ಲಿಫ್ಟ್|ലിഫ്റ്റ്|લિફ્ટ|ਲਿਫਟ|ଲିଫ୍ଟ|لفٹ))/iu;
const LIFT_STUCK_REGEX = /(?:\b(?:stuck|trapped|fasa|fas|phas|atak|ataki|jammed)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:फंस(?:ा|ी|े)?|अडक(?:ला|ली|ले)?|আটকে)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:சிக்கி|ఇరుక్కు|ಸಿಕ್ಕಿ|കുടുങ്ങി|ફસાઈ|ਫਸ|ଫସି|پھنس))/iu;
const SANITATION_REGEX = /(?:\b(?:garbage|trash|kachra|waste|smell|stink|dustbin|sweeping)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:कचरा|गंदगी|दुर्गंधी|আবর্জনা|ময়লা|জাবৰ)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:குப்பை|చెత్త|ಕಸ|മാലിന്യം|કચરો|ਕੂੜਾ|ଅଳିଆ|کوڑا|کچرا))/iu;
const SECURITY_REGEX = /(?:\b(?:guard|security|cctv|stranger|theft|stolen|intruder|trespass|gate\s+(?:broken|open|lock|unmanned))\b|(?:^|[^\p{L}\p{M}\p{N}])(?:चोरी|सुरक्षा|নিরাপত্তা|চুরি|সুৰক্ষা)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:பாதுகாப்பு|திருட்டு|సెక్యూరిటీ|దొంగతనం|ಭದ್ರತೆ|ಕಳ್ಳತನ|സുരക്ഷ|മോഷണം|સુરક્ષા|ચોરી|ਸੁਰੱਖਿਆ|ਚੋਰੀ|ସୁରକ୍ଷା|ଚୋରି|سکیورٹی|چوری))/iu;
const ROAD_REGEX = /(?:\b(?:pothole|potholes|road|pavement|footpath|speed\s+breaker)\b|(?:^|[^\p{L}\p{M}\p{N}])(?:गड्ढा|गड्ढे|खड्डे|रस्ता|सड़क|রাস্তা(?:র|য়)?|পথ)(?=$|[^\p{L}\p{M}\p{N}])|(?:^|[^\p{L}\p{M}\p{N}])(?:சாலை|குழி|రోడ్డు|గుంత|ರಸ್ತೆ|ಗುಂಡಿ|റോഡ്|കുഴി|રસ્તો|ખાડા|ਸੜਕ|ਟੋਏ|ରାସ୍ତା|ଖାଲ|سڑک|گڑھا))/iu;

interface OpenCluster {
  id: string;
  ticket_code?: string;
  title: string;
  summary: string;
  category: string;
  location_tag: string;
}

interface TriageResult {
  detected_language: string;
  english_translation: string;
  title: string;
  summary: string;
  category: string;
  location_tag: string;
  urgency: string;
  urgency_reason: string;
  matched_cluster_id: string | null;
  match_confidence: number;
}

class PayloadTooLargeError extends Error {
  constructor() {
    super("Payload too large");
  }
}

function safeSlice(str: string, maxChars: number): string {
  return Array.from(str).slice(0, maxChars).join("");
}

function collapseWhitespace(str: string): string {
  return str.replace(/\s+/g, " ").trim();
}

function escapeRegex(str: string): string {
  return str.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function normalizeLocation(value: string): string {
  return value
    .trim()
    .toLowerCase()
    .replace(/\b(?:no\.?|number)\b/g, " ")
    .replace(/[/,.\s#-]+/g, " ")
    .trim()
    .replace(/^([a-z])\s+(block|tower|wing)\b/, "$2 $1");
}

function isConcreteLocation(value: string): boolean {
  const norm = normalizeLocation(value);
  return norm.length > 0 && !GENERIC_LOCATIONS.has(norm);
}

function isLocationMatch(a: string, b: string): boolean {
  const x = normalizeLocation(a);
  const y = normalizeLocation(b);
  if (!x || !y || GENERIC_LOCATIONS.has(x) || GENERIC_LOCATIONS.has(y)) {
    return false;
  }
  if (x === y) return true;

  const shorter = x.length <= y.length ? x : y;
  if (!shorter.includes(" ") && shorter.length < 4) {
    return false;
  }

  const rx = new RegExp(`(^|[^a-z0-9])${escapeRegex(x)}($|[^a-z0-9])`);
  const ry = new RegExp(`(^|[^a-z0-9])${escapeRegex(y)}($|[^a-z0-9])`);
  return rx.test(y) || ry.test(x);
}

function extractLocationTag(rawText: string, fallbackUnit: string): string {
  const upperMatch = rawText.match(UPPER_UNIT_REGEX);
  if (upperMatch) return collapseWhitespace(upperMatch[0]);

  const primaryMatch = rawText.match(PRIMARY_LOCATION_REGEX);
  if (primaryMatch) return collapseWhitespace(primaryMatch[0]);

  const floorMatch = rawText.match(FLOOR_LOCATION_REGEX);
  if (floorMatch) return collapseWhitespace(floorMatch[0]);

  return collapseWhitespace(fallbackUnit) || "General Premises";
}

function tokenizeForDedup(text: string): string[] {
  return text
    .toLowerCase()
    .split(/[\s,.;:!?()\-_/।॥\x22\x27“”]+/)
    .filter((t) => (t.length > 2 || /^\d+$/.test(t)) && !DEDUP_STOPWORDS.has(t));
}

function cleanLlmString(
  value: unknown,
  fallback: string,
  maxLen: number,
  singleLine = false,
): string {
  const normalize = (s: string) => (singleLine ? collapseWhitespace(s) : s.trim());
  if (typeof value !== "string") return safeSlice(normalize(fallback), maxLen);
  const cleaned = normalize(value);
  if (!cleaned || PLACEHOLDER_STRINGS.has(cleaned.toLowerCase())) {
    return safeSlice(normalize(fallback), maxLen);
  }
  return safeSlice(cleaned, maxLen);
}

function getAllowedClientKeys(): Set<string> {
  const allowed = new Set<string>();

  const pluralJson = denoRuntime.env.get("SUPABASE_PUBLISHABLE_KEYS");
  if (pluralJson) {
    try {
      const parsed = JSON.parse(pluralJson);
      if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
        for (const val of Object.values(parsed)) {
          if (typeof val === "string" && val.trim().length > 0) {
            allowed.add(val.trim());
          }
        }
      }
    } catch {
      console.error("Failed to parse SUPABASE_PUBLISHABLE_KEYS JSON");
    }
  }

  for (const name of ["SUPABASE_PUBLISHABLE_KEY", "SUPABASE_ANON_KEY"]) {
    const val = denoRuntime.env.get(name)?.trim();
    if (val) allowed.add(val);
  }

  return allowed;
}

async function readBoundedText(
  req: Request,
  maxBytes: number,
): Promise<string> {
  if (!req.body) return "";
  const reader = req.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;

  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (!value) continue;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel();
        throw new PayloadTooLargeError();
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }

  const merged = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    merged.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return new TextDecoder().decode(merged);
}

function sanitizeOpenClusters(input: unknown): OpenCluster[] {
  if (!Array.isArray(input)) return [];
  return input
    .filter((item): item is Record<string, unknown> =>
      Boolean(item && typeof item === "object" && !Array.isArray(item))
    )
    .map((item) => {
      const rawCat = String(item.category ?? "").trim().toLowerCase();
      return {
        id: String(item.id ?? "").trim(),
        ticket_code: typeof item.ticket_code === "string"
          ? item.ticket_code.trim() || undefined
          : undefined,
        title: safeSlice(collapseWhitespace(String(item.title ?? "")), 120),
        summary: safeSlice(collapseWhitespace(String(item.summary ?? "")), 320),
        category: CANONICAL_CATEGORIES.get(rawCat) ?? "Other",
        location_tag: safeSlice(
          collapseWhitespace(String(item.location_tag ?? "General")),
          80,
        ),
      };
    })
    .filter((c) => c.id.length > 0)
    .slice(0, 50);
}

function detectLanguageHeuristic(text: string): string {
  if (/[\u0980-\u09FF]/.test(text)) {
    return ASSAMESE_REGEX.test(text) ? "Assamese" : "Bengali";
  }
  if (/[\u0B80-\u0BFF]/.test(text)) return "Tamil";
  if (/[\u0C00-\u0C7F]/.test(text)) return "Telugu";
  if (/[\u0C80-\u0CFF]/.test(text)) return "Kannada";
  if (/[\u0D00-\u0D7F]/.test(text)) return "Malayalam";
  if (/[\u0A80-\u0AFF]/.test(text)) return "Gujarati";
  if (/[\u0A00-\u0A7F]/.test(text)) return "Punjabi";
  if (/[\u0B00-\u0B7F]/.test(text)) return "Odia";
  if (/[\u0600-\u06FF]/.test(text)) return "Urdu";
  if (/[\u0900-\u097F]/.test(text)) {
    return MARATHI_REGEX.test(text) ? "Marathi" : "Hindi";
  }
  const lower = text.toLowerCase();
  if (
    /\b(?:hai|nahi|paani|pani|bijli|kharaab|kharab|toot|bandh|bhai|kaam|karta|baje|raha|rahi|atak|gayi|gaya|band\s+(?:hai|ho|kar|padi|pada))\b/
      .test(lower)
  ) {
    return "Hinglish";
  }
  return "English";
}

function deterministicFallback(
  rawText: string,
  residentUnit: string,
  openClusters: OpenCluster[],
): TriageResult {
  const lower = rawText.toLowerCase();
  const lang = detectLanguageHeuristic(rawText);

  let category = "Other";
  let urgency = "Medium";
  let urgencyReason = "Standard resident maintenance report";
  let title = "Community maintenance issue reported";

  if (ELEC_CRIT_REGEX.test(lower)) {
    category = "Electricity";
    urgency = "Critical";
    urgencyReason = "Immediate electrical safety hazard reported";
    title = "Electrical wire hazard needs urgent check";
  } else if (DRAIN_REGEX.test(lower)) {
    category = "Roads & Drainage";
    urgency = DRAIN_SEV_REGEX.test(lower) ? "High" : "Medium";
    urgencyReason = "Drainage blockage or sewage hazard";
    title = "Drainage cleanup and repair required";
  } else if (WATER_REGEX.test(lower)) {
    category = "Water";
    const isSevere = WATER_SEV_REGEX.test(lower);
    urgency = isSevere ? "Critical" : "High";
    urgencyReason = isSevere
      ? "Active water leak or supply outage affecting residents"
      : "Water supply disruption";
    title = isSevere
      ? "Major water pipe leak reported"
      : "Water supply issue reported";
  } else if (ELEC_REGEX.test(lower)) {
    category = "Electricity";
    urgency = "High";
    urgencyReason = "Lighting or power outage creating safety risk";
    title = "Streetlight or power outage reported";
  } else if (LIFT_REGEX.test(lower)) {
    category = "Lift & Common Area";
    const isStuck = LIFT_STUCK_REGEX.test(lower);
    urgency = isStuck ? "Critical" : "High";
    urgencyReason = isStuck
      ? "Potential resident entrapment or lift failure"
      : "Inoperable lift affecting senior citizens and residents";
    title = "Common area lift malfunction reported";
  } else if (SANITATION_REGEX.test(lower)) {
    category = "Sanitation";
    urgency = "Medium";
    urgencyReason = "Hygiene and public health inconvenience";
    title = "Sanitation cleanup required";
  } else if (SECURITY_REGEX.test(lower)) {
    category = "Security";
    urgency = "High";
    urgencyReason = "Community security concern";
    title = "Security attention required at premises";
  } else if (ROAD_REGEX.test(lower)) {
    category = "Roads & Drainage";
    urgency = "Medium";
    urgencyReason = "Road surface damage affecting commuters";
    title = "Road surface repair required";
  }

  const locationTag = extractLocationTag(rawText, residentUnit);
  const rawTokens = new Set(tokenizeForDedup(`${rawText} ${locationTag}`));
  const hasConcreteInputLoc = isConcreteLocation(locationTag);

  let matchedClusterId: string | null = null;
  let bestConfidence = 0.0;

  for (const cluster of openClusters) {
    if (cluster.category !== category) continue;

    const hasConcreteClusterLoc = isConcreteLocation(cluster.location_tag);
    const sameLocation = isLocationMatch(locationTag, cluster.location_tag);

    if (hasConcreteInputLoc && hasConcreteClusterLoc && !sameLocation) {
      continue;
    }

    const clusterTokens = Array.from(
      new Set(tokenizeForDedup(`${cluster.summary} ${cluster.location_tag}`)),
    );
    const hits = clusterTokens.filter((t) => rawTokens.has(t)).length;
    const overlapRatio = hits / Math.max(clusterTokens.length, 3);

    const score = sameLocation
      ? Math.min(0.95, 0.72 + overlapRatio * 0.23)
      : hits >= 2
      ? Math.min(0.85, overlapRatio * 0.85)
      : 0.0;

    if (score >= 0.65 && score > bestConfidence) {
      bestConfidence = Number(score.toFixed(2));
      matchedClusterId = cluster.id;
    }
  }

  const compactText = collapseWhitespace(rawText);

  return {
    detected_language: lang,
    english_translation: safeSlice(compactText, 1000),
    title,
    summary: safeSlice(compactText, 200),
    category,
    location_tag: locationTag,
    urgency,
    urgency_reason: urgencyReason,
    matched_cluster_id: matchedClusterId,
    match_confidence: matchedClusterId ? bestConfidence : 0.0,
  };
}

function looksLikeTriageObject(obj: unknown): obj is Record<string, unknown> {
  if (!obj || typeof obj !== "object" || Array.isArray(obj)) return false;
  const rec = obj as Record<string, unknown>;
  return "category" in rec || "title" in rec || "summary" in rec;
}

function extractJson(text: string): Record<string, unknown> {
  const cleaned = text
    .replace(/^```(?:json)?\s*/i, "")
    .replace(/\s*```$/i, "")
    .trim();

  try {
    const direct = JSON.parse(cleaned);
    if (looksLikeTriageObject(direct)) return direct;
  } catch {
    // Fall through to balanced scanner
  }

  for (let s = cleaned.indexOf("{"); s !== -1; s = cleaned.indexOf("{", s + 1)) {
    let depth = 0;
    let inString = false;
    let escaped = false;

    for (let i = s; i < cleaned.length; i++) {
      const ch = cleaned[i];
      if (inString) {
        if (escaped) escaped = false;
        else if (ch === "\\") escaped = true;
        else if (ch === '"') inString = false;
        continue;
      }

      if (ch === '"') {
        inString = true;
      } else if (ch === "{") {
        depth++;
      } else if (ch === "}") {
        depth--;
        if (depth === 0) {
          const candidate = cleaned.slice(s, i + 1);
          try {
            const parsed = JSON.parse(candidate);
            if (looksLikeTriageObject(parsed)) return parsed;
          } catch {
            // Try next "{" in case prose contained non-JSON braces or stray quotes
          }
          break;
        }
      }
    }
  }

  throw new Error("No valid triage JSON object found in LLM output");
}

function sanitizeResult(
  raw: Record<string, unknown>,
  fallback: TriageResult,
  openClusters: OpenCluster[],
): TriageResult {
  const idLookup = new Map<string, string>();
  for (const c of openClusters) {
    idLookup.set(c.id, c.id);
    idLookup.set(c.id.toLowerCase(), c.id);
    if (c.ticket_code) {
      idLookup.set(c.ticket_code.trim().toUpperCase(), c.id);
    }
  }

  const rawMatch = typeof raw.matched_cluster_id === "string"
    ? raw.matched_cluster_id.trim()
    : "";
  const matchedClusterId =
    rawMatch && !PLACEHOLDER_STRINGS.has(rawMatch.toLowerCase())
      ? (idLookup.get(rawMatch) ??
        idLookup.get(rawMatch.toLowerCase()) ??
        idLookup.get(rawMatch.toUpperCase()) ??
        null)
      : null;

  let rawConfidence: number;
  if (typeof raw.match_confidence === "number") {
    rawConfidence = raw.match_confidence;
  } else {
    const numMatch = String(raw.match_confidence ?? "").match(/-?(?:\d+(?:\.\d+)?|\.\d+)/);
    rawConfidence = numMatch ? Number(numMatch[0]) : 0.0;
  }
  if (!Number.isFinite(rawConfidence) || rawConfidence < 0 || rawConfidence > 100) {
    rawConfidence = 0.0;
  } else if (rawConfidence > 1) {
    rawConfidence = rawConfidence / 100;
  }
  const confidence = Math.max(0, Math.min(1, rawConfidence));

  const detectedLanguage = typeof raw.detected_language === "string"
    ? (CANONICAL_LANGUAGES.get(raw.detected_language.trim().toLowerCase()) ??
      fallback.detected_language)
    : fallback.detected_language;

  const category = typeof raw.category === "string"
    ? (CANONICAL_CATEGORIES.get(raw.category.trim().toLowerCase()) ??
      fallback.category)
    : fallback.category;

  const urgency = typeof raw.urgency === "string"
    ? (CANONICAL_URGENCIES.get(raw.urgency.trim().toLowerCase()) ??
      fallback.urgency)
    : fallback.urgency;

  return {
    detected_language: detectedLanguage,
    english_translation: cleanLlmString(
      raw.english_translation,
      fallback.english_translation,
      1000,
    ),
    title: cleanLlmString(raw.title, fallback.title, 90, true),
    summary: cleanLlmString(raw.summary, fallback.summary, 320, true),
    category,
    location_tag: cleanLlmString(
      raw.location_tag,
      fallback.location_tag,
      80,
      true,
    ),
    urgency,
    urgency_reason: cleanLlmString(
      raw.urgency_reason,
      fallback.urgency_reason,
      160,
      true,
    ),
    matched_cluster_id: confidence >= 0.65 ? matchedClusterId : null,
    match_confidence:
      matchedClusterId && confidence >= 0.65
        ? Number(confidence.toFixed(2))
        : 0.0,
  };
}

function decodeBase64ToBytes(b64: string): Uint8Array {
  const cleaned = b64.replace(/\s+/g, "");
  const bin = atob(cleaned);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) {
    bytes[i] = bin.charCodeAt(i);
  }
  return bytes;
}

async function transcribeWithGroq(
  audioBytes: Uint8Array,
  mimeType: string,
  groqKey: string,
): Promise<string | null> {
  const ext = mimeType.includes("webm")
    ? "webm"
    : mimeType.includes("ogg")
    ? "ogg"
    : mimeType.includes("mp4") || mimeType.includes("m4a")
    ? "m4a"
    : "wav";
  const model = denoRuntime.env.get("GROQ_STT_MODEL")?.trim() ||
    "whisper-large-v3-turbo";

  const form = new FormData();
  form.append(
    "file",
    new File([audioBytes.slice().buffer as ArrayBuffer], `recording.${ext}`, {
      type: mimeType || "audio/wav",
    }),
  );
  form.append("model", model);
  form.append("response_format", "json");
  form.append("temperature", "0");

  const res = await fetch(
    "https://api.groq.com/openai/v1/audio/transcriptions",
    {
      method: "POST",
      signal: AbortSignal.timeout(15000),
      headers: { Authorization: `Bearer ${groqKey}` },
      body: form,
    },
  );
  if (!res.ok) {
    console.error("Groq Whisper error:", res.status, await res.text());
    return null;
  }
  const data = await res.json();
  return typeof data?.text === "string" ? data.text.trim() : null;
}

async function transcribeWithGemini(
  audioBase64: string,
  mimeType: string,
  geminiKey: string,
): Promise<string | null> {
  const model = denoRuntime.env.get("GEMINI_MODEL")?.trim() ||
    "gemini-3.5-flash-lite";
  const url =
    `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`;
  const res = await fetch(url, {
    method: "POST",
    signal: AbortSignal.timeout(15000),
    headers: {
      "x-goog-api-key": geminiKey,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      contents: [
        {
          role: "user",
          parts: [
            {
              text:
                "Transcribe this spoken community complaint accurately in its original language (Hindi, Bengali, Assamese, Marathi, Tamil, Telugu, Kannada, Malayalam, Gujarati, Punjabi, Odia, Urdu, Hinglish, or English). Return ONLY the transcript text with no commentary.",
            },
            {
              inlineData: {
                mimeType: mimeType || "audio/wav",
                data: audioBase64,
              },
            },
          ],
        },
      ],
      generationConfig: {
        temperature: 0.0,
        maxOutputTokens: 512,
      },
    }),
  });
  if (!res.ok) {
    console.error("Gemini STT error:", res.status, await res.text());
    return null;
  }
  const data = await res.json();
  const text = data?.candidates?.[0]?.content?.parts?.[0]?.text;
  return typeof text === "string" ? text.trim() : null;
}

async function handleTranscribe(body: Record<string, unknown>): Promise<Response> {
  const audioBase64 = typeof body.audio_base64 === "string"
    ? body.audio_base64.trim()
    : "";
  const mimeType = typeof body.mime_type === "string"
    ? body.mime_type.trim().toLowerCase()
    : "audio/wav";

  if (!audioBase64) {
    return new Response(
      JSON.stringify({ error: "audio_base64 is required" }),
      {
        status: 400,
        headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
      },
    );
  }

  const groqKey = denoRuntime.env.get("GROQ_API_KEY")?.trim();
  const geminiKey = denoRuntime.env.get("GEMINI_API_KEY")?.trim();

  if (!groqKey && !geminiKey) {
    return new Response(
      JSON.stringify({
        error:
          "No voice model configured. Set GROQ_API_KEY (free Groq Whisper) or GEMINI_API_KEY via `supabase secrets set`.",
      }),
      {
        status: 503,
        headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
      },
    );
  }

  let transcript: string | null = null;

  // 1. Primary: Groq whisper-large-v3-turbo (2,000 RPD, 8 hrs audio/day free)
  if (groqKey) {
    try {
      const audioBytes = decodeBase64ToBytes(audioBase64);
      transcript = await transcribeWithGroq(audioBytes, mimeType, groqKey);
    } catch (e) {
      console.error("Groq transcription failed, trying fallback:", e);
    }
  }

  // 2. Backup: Google Gemini native audio transcription (free tier)
  if (!transcript && geminiKey) {
    try {
      transcript = await transcribeWithGemini(audioBase64, mimeType, geminiKey);
    } catch (e) {
      console.error("Gemini transcription failed:", e);
    }
  }

  if (!transcript) {
    return new Response(
      JSON.stringify({
        error: "Could not transcribe audio. Please try speaking again.",
      }),
      {
        status: 502,
        headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
      },
    );
  }

  return new Response(JSON.stringify({ text: transcript }), {
    status: 200,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

async function callGroqChat(
  groqKey: string,
  model: string,
  systemPrompt: string,
  userPayload: string,
  budget: number,
): Promise<Record<string, unknown> | null> {
  const res = await fetch("https://api.groq.com/openai/v1/chat/completions", {
    method: "POST",
    signal: AbortSignal.timeout(budget),
    headers: {
      Authorization: `Bearer ${groqKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      model,
      max_tokens: 1024,
      temperature: 0.1,
      response_format: { type: "json_object" },
      messages: [
        { role: "system", content: systemPrompt },
        { role: "user", content: userPayload },
      ],
    }),
  });
  if (res.ok) {
    const data = await res.json();
    const content = data?.choices?.[0]?.message?.content;
    if (typeof content === "string") return extractJson(content);
  } else {
    console.error(`Groq (${model}) error:`, res.status, await res.text());
  }
  return null;
}

async function callLLM(
  rawText: string,
  residentUnit: string,
  openClusters: OpenCluster[],
): Promise<Record<string, unknown> | null> {
  const systemPrompt =
    `You are Awaaz's multilingual community triage engine for Indian residential societies and municipal wards.
Return ONLY valid JSON matching this exact schema (no markdown, no explanation):
{
  "detected_language": "Hindi | Bengali | Assamese | English | Hinglish | Marathi | Tamil | Telugu | Kannada | Malayalam | Gujarati | Punjabi | Odia | Urdu | Other",
  "english_translation": "Clean, neutral English translation",
  "title": "Short 5-8 word operational headline in English",
  "summary": "1-2 sentence factual summary in English for the caretaker",
  "category": "Water | Electricity | Sanitation | Security | Lift & Common Area | Roads & Drainage | Other",
  "location_tag": "Extracted block/floor/street/landmark, falling back to resident_unit",
  "urgency": "Low | Medium | High | Critical",
  "urgency_reason": "Short operational reason",
  "matched_cluster_id": "Exact UUID id from open_clusters (NOT ticket_code) if semantically the SAME physical issue, else null",
  "match_confidence": 0.0
}
match_confidence MUST be a decimal between 0.0 and 1.0 (never 0-100).`;

  const userPayload = JSON.stringify({
    raw_dictated_text: rawText,
    resident_unit: residentUnit,
    open_clusters: openClusters.slice(0, 25),
  });

  const deadlineMs = Date.now() + TOTAL_LLM_BUDGET_MS;

  // 1. Primary (Free Tier, no card): Groq — openai/gpt-oss-120b (1K RPD, 200K TPD) -> openai/gpt-oss-20b (1K RPD, 200K TPD)
  const groqKey = denoRuntime.env.get("GROQ_API_KEY")?.trim();
  if (groqKey) {
    const primaryModel = denoRuntime.env.get("GROQ_MODEL")?.trim() ||
      "openai/gpt-oss-120b";
    const groqModels = primaryModel === "openai/gpt-oss-20b"
      ? [primaryModel]
      : [primaryModel, "openai/gpt-oss-20b"];

    for (const model of groqModels) {
      const budget = Math.min(PER_PROVIDER_CAP_MS, deadlineMs - Date.now());
      if (budget < 1500) break;
      try {
        const parsed = await callGroqChat(
          groqKey,
          model,
          systemPrompt,
          userPayload,
          budget,
        );
        if (parsed) return parsed;
      } catch (e) {
        console.error(`Groq (${model}) failed, trying next model:`, e);
      }
    }
  }

  // 2. Backup Free Tier: Google Gemini (gemini-3.5-flash-lite — free on Google AI Studio)
  const geminiKey = denoRuntime.env.get("GEMINI_API_KEY")?.trim();
  if (geminiKey) {
    const budget = Math.min(PER_PROVIDER_CAP_MS, deadlineMs - Date.now());
    if (budget >= 1500) {
      try {
        const model = denoRuntime.env.get("GEMINI_MODEL")?.trim() ||
          "gemini-3.5-flash-lite";
        const url =
          `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`;
        const res = await fetch(url, {
          method: "POST",
          signal: AbortSignal.timeout(budget),
          headers: {
            "x-goog-api-key": geminiKey,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            systemInstruction: { parts: [{ text: systemPrompt }] },
            contents: [{ role: "user", parts: [{ text: userPayload }] }],
            generationConfig: {
              temperature: 0.1,
              maxOutputTokens: 1024,
              responseMimeType: "application/json",
            },
          }),
        });
        if (res.ok) {
          const data = await res.json();
          const content = data?.candidates?.[0]?.content?.parts?.[0]?.text;
          if (typeof content === "string") return extractJson(content);
        } else {
          console.error("Gemini error:", res.status, await res.text());
        }
      } catch (e) {
        console.error("Gemini request failed, trying next provider:", e);
      }
    }
  }

  // 3. Optional OpenAI fallback
  const openAiKey = denoRuntime.env.get("OPENAI_API_KEY")?.trim();
  if (openAiKey) {
    const budget = Math.min(PER_PROVIDER_CAP_MS, deadlineMs - Date.now());
    if (budget >= 1500) {
      try {
        const res = await fetch("https://api.openai.com/v1/chat/completions", {
          method: "POST",
          signal: AbortSignal.timeout(budget),
          headers: {
            Authorization: `Bearer ${openAiKey}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            model: denoRuntime.env.get("OPENAI_MODEL")?.trim() || "gpt-4o-mini",
            max_tokens: 1024,
            temperature: 0.1,
            response_format: { type: "json_object" },
            messages: [
              { role: "system", content: systemPrompt },
              { role: "user", content: userPayload },
            ],
          }),
        });
        if (res.ok) {
          const data = await res.json();
          const content = data?.choices?.[0]?.message?.content;
          if (typeof content === "string") return extractJson(content);
        } else {
          console.error("OpenAI error:", res.status, await res.text());
        }
      } catch (e) {
        console.error("OpenAI request failed, trying next provider:", e);
      }
    }
  }

  // 4. Optional Anthropic fallback
  const anthropicKey = denoRuntime.env.get("ANTHROPIC_API_KEY")?.trim();
  if (anthropicKey) {
    const budget = Math.min(PER_PROVIDER_CAP_MS, deadlineMs - Date.now());
    if (budget >= 1500) {
      try {
        const res = await fetch("https://api.anthropic.com/v1/messages", {
          method: "POST",
          signal: AbortSignal.timeout(budget),
          headers: {
            "x-api-key": anthropicKey,
            "anthropic-version": "2023-06-01",
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            model: denoRuntime.env.get("ANTHROPIC_MODEL")?.trim() || "claude-haiku-4-5",
            max_tokens: 1024,
            temperature: 0.1,
            system: systemPrompt,
            messages: [{ role: "user", content: userPayload }],
          }),
        });
        if (res.ok) {
          const data = await res.json();
          const content = data?.content?.[0]?.text;
          if (typeof content === "string") return extractJson(content);
        } else {
          console.error("Anthropic error:", res.status, await res.text());
        }
      } catch (e) {
        console.error("Anthropic request failed:", e);
      }
    }
  }

  return null;
}

denoRuntime.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    const reqHeaders = req.headers.get("access-control-request-headers");
    return new Response("ok", {
      headers: {
        ...CORS_HEADERS,
        ...(reqHeaders ? { "Access-Control-Allow-Headers": reqHeaders } : {}),
      },
    });
  }
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
    });
  }

  const allowedKeys = getAllowedClientKeys();
  if (allowedKeys.size > 0) {
    const apiKeyHeader = req.headers.get("apikey")?.trim() ?? "";
    const authHeader = req.headers.get("authorization")?.trim() ?? "";
    const bearerToken = authHeader.toLowerCase().startsWith("bearer ")
      ? authHeader.slice(7).trim()
      : "";
    if (!allowedKeys.has(apiKeyHeader) && !allowedKeys.has(bearerToken)) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
      });
    }
  }

  const contentLength = Number(req.headers.get("content-length") ?? "0");
  if (Number.isFinite(contentLength) && contentLength > MAX_BODY_BYTES) {
    return new Response(JSON.stringify({ error: "Payload too large" }), {
      status: 413,
      headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
    });
  }

  try {
    const rawBody = await readBoundedText(req, MAX_BODY_BYTES);
    const body = JSON.parse(rawBody);
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return new Response(
        JSON.stringify({ error: "Request body must be a JSON object" }),
        {
          status: 400,
          headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
        },
      );
    }

    if (body.action === "transcribe") {
      return await handleTranscribe(body as Record<string, unknown>);
    }

    if (rawBody.length > MAX_TEXT_BODY_BYTES) {
      return new Response(JSON.stringify({ error: "Payload too large" }), {
        status: 413,
        headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
      });
    }

    const rawText = typeof body.raw_dictated_text === "string"
      ? safeSlice(body.raw_dictated_text.trim(), 4000)
      : "";
    const residentUnit = typeof body.resident_unit === "string"
      ? (safeSlice(collapseWhitespace(body.resident_unit), 80) || "General")
      : "General";
    const openClusters = sanitizeOpenClusters(body.open_clusters);

    if (!rawText || !WORD_CONTENT_REGEX.test(rawText)) {
      return new Response(
        JSON.stringify({
          error: "raw_dictated_text must include actual words",
        }),
        {
          status: 400,
          headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
        },
      );
    }

    const fallback = deterministicFallback(rawText, residentUnit, openClusters);
    let result = fallback;

    try {
      const llmJson = await callLLM(rawText, residentUnit, openClusters);
      if (llmJson) {
        result = sanitizeResult(llmJson, fallback, openClusters);
      }
    } catch (llmError) {
      console.error("LLM triage failed, using deterministic fallback:", llmError);
    }

    return new Response(JSON.stringify(result), {
      status: 200,
      headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
    });
  } catch (err) {
    if (err instanceof PayloadTooLargeError) {
      return new Response(JSON.stringify({ error: "Payload too large" }), {
        status: 413,
        headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
      });
    }
    return new Response(
      JSON.stringify({
        error: err instanceof Error ? err.message : "Invalid request",
      }),
      {
        status: 400,
        headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
      },
    );
  }
});
