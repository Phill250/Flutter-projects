# Country Trivia — Master Plan

## 1. Overview

A Flutter trivia game where users identify countries by their flags. Each round presents a flag image and four country-name options. The user has up to 3 attempts per question, with decreasing point rewards (10 → 8 → 5). After all attempts are exhausted, the correct answer is revealed and no points are awarded.

---

## 2. Architecture: MVVM + Provider

```
┌─────────────────────────────────────────────────────┐
│                      UI Layer                        │
│  (Widgets — StatelessWidget / StatefulWidget)       │
│  - FlagDisplayWidget                                │
│  - AnswerOptionWidget                               │
│  - ScoreBoardWidget                                 │
│  - GameScreen                                       │
│  - ResultOverlayWidget                              │
└──────────────────────┬──────────────────────────────┘
                       │ reads / listens
                       ▼
┌─────────────────────────────────────────────────────┐
│                   ViewModel Layer                     │
│  (ChangeNotifier — exposed via Provider)             │
│  - GameViewModel                                     │
│    • currentQuestion                                 │
│    • score                                           │
│    • attemptsRemaining                               │
│    • gameState (loading / playing / revealed)        │
│    • answerQuestion(String)                          │
│    • nextQuestion()                                  │
│    • resetGame()                                     │
└──────────────────────┬──────────────────────────────┘
                       │ calls
                       ▼
┌─────────────────────────────────────────────────────┐
│                    Model Layer                        │
│  - Country (name, iso2, iso3, flagUrl)               │
│  - Question (correctCountry, options[])              │
│  - GameState enum                                    │
│  - AttemptResult enum                                │
└──────────────────────┬──────────────────────────────┘
                       │ uses
                       ▼
┌─────────────────────────────────────────────────────┐
│                   Repository Layer                    │
│  - CountryRepository                                 │
│    • fetchCountries() → List<Country>                │
│    • generateQuestion(playedCodes) → Question        │
│  - FlagImageService                                  │
│    • getFlagUrl(String iso2) → String                │
└─────────────────────────────────────────────────────┘
```

### Why MVVM + Provider?

| Concern | Solution |
|---------|----------|
| Separation of UI and business logic | ViewModel holds all game state; widgets only render |
| Testability | ViewModel and Repository are pure Dart — unit-testable without widgets |
| Reactive UI | `ChangeNotifier` + `Consumer`/`context.watch` auto-rebuilds on state change |
| Simplicity | Provider is lightweight, officially recommended, no code-gen needed |

---

## 3. Data Flow

```
App Launch
    │
    ▼
GameViewModel.init()
    │
    ├──► CountryRepository.fetchCountries()
    │        │
    │        ▼
    │    HTTP GET https://countriesnow.space/api/v0.1/countries/flag/images
    │        │
    │        ▼
    │    Parse JSON → List<Country>
    │
    ▼
GameViewModel generates Question
    │
    ├── Filter out countries whose ISO2 is in _playedIso2Codes
    ├── If fewer than 4 remain → clear set, use full list
    ├── Pick random country as correct answer
    ├── Add correct.iso2 to _playedIso2Codes
    ├── Pick 3 random distinct countries as distractors
    ├── Shuffle all 4 options
    │
    ▼
UI renders flag (flagcdn.com/w320/{iso2}.png) + 4 option buttons
    │
    ▼
User taps an option
    │
    ▼
GameViewModel.answerQuestion(selectedName)
    │
    ├── Correct? → award points (10/8/5 based on attempt #), advance
    └── Wrong?   → decrement attempts, reveal correct if exhausted
```

---

## 4. Scoring Rules

| Attempt | Points |
|---------|--------|
| 1st (first try) | 10 |
| 2nd (second try) | 8 |
| 3rd (third try) | 5 |
| All 3 exhausted | 0 (correct answer revealed) |

---

## 5. Duplicate Prevention — Tracking Played Countries

To ensure no country appears twice during a game session, the app tracks played countries using their ISO2 code.

### Strategy: In-Memory Set with Session Reset

```
┌─────────────────────────────────────────────────────┐
│                  GameViewModel                       │
│                                                     │
│  Set<String> _playedIso2Codes = {}                  │
│                                                     │
│  generateQuestion():                                │
│    available = countries.where(                     │
│      (c) => !_playedIso2Codes.contains(c.iso2)      │
│    ).toList()                                       │
│                                                     │
│    if (available.length < 4) {                      │
│      _playedIso2Codes.clear();  // reset when pool  │
│      available = countries;     // is exhausted      │
│    }                                                │
│                                                     │
│    correct = random from available                  │
│    _playedIso2Codes.add(correct.iso2)               │
│    distractors = 3 random from remaining available  │
│    options = shuffle([correct, ...distractors])     │
└─────────────────────────────────────────────────────┘
```

### Why ISO2 as the unique key?

- ISO2 codes are unique per country (e.g., `US`, `DE`, `JP`)
- Short strings — efficient for `Set` lookups
- Consistent with the flag CDN URL pattern

### When does tracking reset?

| Event | Behavior |
|-------|----------|
| App restart | Set is cleared (new session) |
| User taps "Play Again" | Set is cleared (new game) |
| All ~250 countries exhausted | Set auto-clears, pool refreshes |

### Optional Enhancement: Persist Across Sessions

If we want to avoid repeats even across app restarts:

```dart
// In GameViewModel
static const _kPlayedKey = 'played_iso2_codes';

Future<void> _loadPlayedCodes() async {
  final prefs = await SharedPreferences.getInstance();
  _playedIso2Codes = prefs.getStringList(_kPlayedKey)?.toSet() ?? {};
}

Future<void> _savePlayedCodes() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setStringList(_kPlayedKey, _playedIso2Codes.toList());
}
```

> **Recommendation:** Start with in-memory tracking (simpler, no extra dependency). Add SharedPreferences persistence as a Phase 5 enhancement.

### Edge Case: Pool Exhaustion

With ~250 countries and 4 options per question, the pool runs out after ~62 questions. When `available.length < 4`:

1. Clear `_playedIso2Codes`
2. Regenerate from full country list
3. Continue gameplay seamlessly

This ensures the game never gets stuck, even during long sessions.

---

## 6. API Details

### Country Data Endpoint

- **URL:** `https://countriesnow.space/api/v0.1/countries/flag/images`
- **Method:** `GET`
- **Response:**
  ```json
  {
    "error": false,
    "msg": "flags images retrieved",
    "data": [
      {
        "name": "Afghanistan",
        "flag": "https://upload.wikimedia.org/...",
        "iso2": "AF",
        "iso3": "AFG"
      }
    ]
  }
  ```
- **Fields used:** `name`, `iso2`

### Flag Image CDN

- **URL pattern:** `https://flagcdn.com/w320/{iso2_lowercase}.png`
- **Example:** `https://flagcdn.com/w320/us.png` → United States flag
- **Sizes available:** w20, w40, w80, w160, w320, w640, w1280, w2560

---

## 7. Project Structure

```
lib/
├── main.dart                          # App entry, MultiProvider setup
├── app.dart                           # MaterialApp + theme config
├── core/
│   ├── constants/
│   │   ├── api_constants.dart          # API URLs, flag CDN pattern
│   │   └── app_constants.dart          # Scoring values, attempt count
│   ├── enums/
│   │   └── game_state.dart            # GameState enum
│   ├── theme/
│   │   └── app_theme.dart             # ThemeData, colors, text styles
│   └── utils/
│       └── shuffle_util.dart          # Randomization helpers
├── data/
│   ├── models/
│   │   ├── country.dart               # Country model (fromJson)
│   │   └── question.dart              # Question model
│   ├── repository/
│   │   └── country_repository.dart    # HTTP fetch + question generation
│   └── services/
│       ├── api_service.dart           # Dio/HTTP client wrapper
│       └── flag_image_service.dart    # Flag URL builder
├── viewmodels/
│   └── game_view_model.dart           # GameViewModel (ChangeNotifier)
└── views/
    ├── screens/
    │   ├── splash_screen.dart         # Loading while fetching countries
    │   └── game_screen.dart           # Main game screen
    └── widgets/
        ├── flag_display.dart          # Flag image with loading/error states
        ├── answer_option.dart         # Single answer button
        ├── answer_options_grid.dart   # 2x2 grid of options
        ├── score_board.dart           # Current score + attempt indicator
        ├── attempt_indicator.dart      # Visual dots for remaining attempts
        └── result_overlay.dart        # Correct/wrong feedback overlay
```

---

## 8. Dependencies

| Package | Purpose |
|---------|---------|
| `provider` | State management (ChangeNotifier pattern) |
| `http` | HTTP requests to countries API |
| `cached_network_image` | Efficient flag image loading with cache |

---

## 9. State Management Design

### GameViewModel (ChangeNotifier)

```dart
class GameViewModel extends ChangeNotifier {
  // Private state
  List<Country> _countries = [];
  Question? _currentQuestion;
  int _score = 0;
  int _attemptsRemaining = 3;
  int _currentAttempt = 0;        // 0 = first attempt
  GameState _gameState = GameState.loading;
  String? _selectedAnswer;
  bool _wasCorrect = false;
  Set<String> _playedIso2Codes = {};  // ← tracks played countries

  // Getters
  List<Country> get countries => _countries;
  Question? get currentQuestion => _currentQuestion;
  int get score => _score;
  int get attemptsRemaining => _attemptsRemaining;
  int get currentAttempt => _currentAttempt;
  GameState get gameState => _gameState;
  String? get selectedAnswer => _selectedAnswer;
  bool get wasCorrect => _wasCorrect;
  int get playedCount => _playedIso2Codes.length;

  // Actions
  Future<void> init() async { ... }
  void answerQuestion(String selectedName) { ... }
  void nextQuestion() { ... }
  void resetGame() { ... }
}
```

### GameState Enum

```dart
enum GameState {
  loading,     // Fetching countries from API
  ready,       // Question displayed, awaiting answer
  answered,    // Answer selected, showing feedback
  revealed,    // All attempts exhausted, correct answer shown
}
```

---

## 10. UI/UX Design

### Game Screen Layout

```
┌─────────────────────────────────┐
│  Country Trivia          Score  │  ← AppBar with score
│                          120    │
├─────────────────────────────────┤
│                                 │
│         ┌───────────┐           │
│         │           │           │
│         │   FLAG    │           │  ← Flag image (w320)
│         │  IMAGE    │           │
│         │           │           │
│         └───────────┘           │
│                                 │
│    Which country is this?       │  ← Prompt text
│                                 │
│    ● ● ○                        │  ← Attempt indicator (3 dots)
│                                 │
│    ┌─────────┐ ┌─────────┐     │
│    │ Option A│ │ Option B│     │  ← 2x2 grid
│    └─────────┘ └─────────┘     │
│    ┌─────────┐ ┌─────────┐     │
│    │ Option C│ │ Option D│     │
│    └─────────┘ └─────────┘     │
│                                 │
└─────────────────────────────────┘
```

### Answer Feedback States

| State | Visual |
|-------|--------|
| Default | White background, black text |
| Correct (selected) | Green background, white text |
| Wrong (selected) | Red background, white text |
| Disabled (after answer) | Greyed out, not tappable |
| Reveal (correct answer) | Green border highlight |

### Color Palette

| Element | Color |
|---------|-------|
| Primary | Indigo (#3F51B5) |
| Correct | Green (#4CAF50) |
| Wrong | Red (#F44336) |
| Background | Light grey (#F5F5F5) |
| Card | White |

---

## 11. Error Handling

| Scenario | Handling |
|----------|----------|
| API fetch failure | Show error screen with retry button |
| Flag image load failure | Show placeholder icon (flag outline) |
| Network timeout | 10-second timeout, then error state |
| Empty API response | Show "No countries available" message |

---

## 12. Testing Strategy

### Unit Tests

| Component | Test Cases |
|-----------|------------|
| `Country.fromJson` | Parses valid JSON, handles missing fields |
| `CountryRepository.generateQuestion` | Returns 4 unique options, includes correct answer |
| `CountryRepository.generateQuestion` | Excludes played countries from options |
| `GameViewModel.answerQuestion` | Correct answer awards right points, wrong answer decrements attempts |
| `GameViewModel` scoring | 1st=10, 2nd=8, 3rd=5, exhausted=0 |
| `GameViewModel` deduplication | Played ISO2 codes are tracked and excluded |
| `GameViewModel` pool reset | When pool < 4, clears played set and continues |
| `FlagImageService` | Builds correct URL for given iso2 |

### Widget Tests

| Screen | Test Cases |
|--------|------------|
| `GameScreen` | Renders flag, 4 options, score display |
| `GameScreen` | Tapping correct option updates score |
| `GameScreen` | Tapping wrong option shows feedback |
| `GameScreen` | Exhausting attempts reveals correct answer |

### Integration Tests

| Flow | Test Cases |
|------|------------|
| Full game round | Load → Answer → Next question → Score updates |
| Complete game | Play through multiple rounds, verify score accumulation |

---

## 13. Implementation Phases

### Phase 1: Foundation
1. Add dependencies (`provider`, `http`, `cached_network_image`)
2. Create constants and enums
3. Create `Country` and `Question` models
4. Create `ApiService` and `CountryRepository`
5. Create `FlagImageService`

### Phase 2: ViewModel
1. Implement `GameViewModel` with all state and actions
2. Write unit tests for ViewModel logic

### Phase 3: UI
1. Create theme and styling
2. Build `GameScreen` layout
3. Build individual widgets (FlagDisplay, AnswerOption, ScoreBoard, etc.)
4. Wire up Provider at app root

### Phase 4: Polish
1. Add loading/error states
2. Add animations (correct/wrong feedback, transitions)
3. Add attempt indicator dots
4. Write widget tests
5. Integration testing

### Phase 5: Enhancements (Optional)
1. Difficulty levels (more options, fewer attempts)
2. Timer per question
3. High score persistence (SharedPreferences)
4. Sound effects
5. Streak bonuses

---

## 14. Key Design Decisions

| Decision | Rationale |
|----------|-----------|
| Fetch all countries once | Single API call, generate questions locally — faster rounds, no per-question latency |
| Shuffle options each question | Prevents pattern recognition, adds replay value |
| `cached_network_image` for flags | Reduces bandwidth, instant display for repeated flags |
| `ChangeNotifier` over `Bloc` | Simpler for single-screen game, less boilerplate |
| Separate `FlagImageService` | Single responsibility — easy to swap CDN or add fallbacks |
| Repository pattern | Abstracts data source — easy to mock for tests or swap to local DB |
| `Set<String>` for played tracking | O(1) lookup, memory-efficient, simple session reset |
| ISO2 as unique key | Unique per country, short strings, matches flag CDN pattern |

---

## 15. File-by-File Implementation Notes

### `lib/main.dart`
- Wrap app in `MultiProvider` with `ChangeNotifierProvider<GameViewModel>`
- Call `GameViewModel.init()` on app start
- Use `MaterialApp` with custom theme

### `lib/data/models/country.dart`
- Fields: `name`, `iso2`, `iso3`
- Factory `Country.fromJson(Map<String, dynamic>)`
- `flagUrl` getter → `FlagImageService.getFlagUrl(iso2)`

### `lib/data/models/question.dart`
- Fields: `correctCountry` (Country), `options` (List<Country>)
- `options` always contains 4 unique countries including the correct one

### `lib/data/repository/country_repository.dart`
- `fetchCountries()` → GET request, parse JSON, return `List<Country>`
- `generateQuestion(Set<String> playedCodes)` → filter out played countries, pick random correct + 3 random distractors, shuffle

### `lib/viewmodels/game_view_model.dart`
- Holds all game state as private fields with public getters
- `_playedIso2Codes` — `Set<String>` tracking played country ISO2 codes
- `answerQuestion(String)` — core game logic
- `nextQuestion()` — reset attempts, generate new question (excludes played countries)
- `resetGame()` — reset score, clear played codes, generate new question

### `lib/views/screens/game_screen.dart`
- `Consumer<GameViewModel>` for reactive rebuilds
- Shows `SplashScreen` while loading
- Shows error state with retry on failure
- Main game UI when ready

### `lib/views/widgets/flag_display.dart`
- Uses `CachedNetworkImage` with loading placeholder
- Error widget shows `Icons.flag_outlined`
- Fixed aspect ratio container

### `lib/views/widgets/answer_option.dart`
- `InkWell` or `ElevatedButton` with dynamic styling
- Disabled state after answer is revealed
- Color changes based on selection correctness

---

## 16. API Response — Sample Data Structure

```json
{
  "error": false,
  "msg": "flags images retrieved",
  "data": [
    {
      "name": "United States",
      "flag": "https://upload.wikimedia.org/wikipedia/en/a/a4/Flag_of_the_United_States.svg",
      "iso2": "US",
      "iso3": "USA"
    },
    {
      "name": "Germany",
      "flag": "https://upload.wikimedia.org/wikipedia/en/b/ba/Flag_of_Germany.svg",
      "iso2": "DE",
      "iso3": "DEU"
    }
  ]
}
```

**Total countries available:** ~250

---

## 17. Flag CDN URL Examples

| Country | ISO2 | URL |
|---------|------|-----|
| United States | US | `https://flagcdn.com/w320/us.png` |
| Germany | DE | `https://flagcdn.com/w320/de.png` |
| Japan | JP | `https://flagcdn.com/w320/jp.png` |
| Brazil | BR | `https://flagcdn.com/w320/br.png` |

---

## 18. Execution Tickets

### Dependency Graph

```
T01 ──► T02 ──► T03 ──► T04 ──► T05 ──► T06 ──► T07 ──► T08 ──► T09 ──► T10 ──► T11 ──► T12 ──► T13 ──► T14
                                                                                                                                  │
T15 ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
                                                                                                                                  │
T16 ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
                                                                                                                                  │
T17 ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

### Parallel Execution Groups

| Group | Tickets | Rationale |
|-------|---------|-----------|
| **Group A** | T01, T02, T03, T04 | All independent — no shared files |
| **Group B** | T05, T06, T07 | All independent — no shared files |
| **Group C** | T08, T09, T10, T11, T12 | All independent — no shared files |
| **Group D** | T13, T14, T15, T16, T17 | All independent — no shared files |

> **Key:** Tickets within the same group can be developed in parallel. Groups must complete in order (A → B → C → D).

---

### Phase 1: Foundation (Group A)

#### T01 — Add Project Dependencies
- **Description:** Add `provider`, `http`, and `cached_network_image` to `pubspec.yaml`
- **Files:** `pubspec.yaml`
- **Acceptance Criteria:**
  - [ ] `provider: ^6.1.2` added
  - [ ] `http: ^1.2.2` added
  - [ ] `cached_network_image: ^3.4.1` added
  - [ ] `flutter pub get` succeeds
- **Depends on:** None
- **Est:** 0.5h

---

#### T02 — Create Core Constants and Enums
- **Description:** Create `api_constants.dart`, `app_constants.dart`, and `game_state.dart`
- **Files:**
  - `lib/core/constants/api_constants.dart`
  - `lib/core/constants/app_constants.dart`
  - `lib/core/enums/game_state.dart`
- **Acceptance Criteria:**
  - [ ] `ApiConstants.countriesUrl` = `https://countriesnow.space/api/v0.1/countries/flag/images`
  - [ ] `ApiConstants.flagCdnPattern` = `https://flagcdn.com/w320/{iso}.png`
  - [ ] `AppConstants.maxAttempts` = 3
  - [ ] `AppConstants.pointsFirstAttempt` = 10
  - [ ] `AppConstants.pointsSecondAttempt` = 8
  - [ ] `AppConstants.pointsThirdAttempt` = 5
  - [ ] `GameState` enum has: `loading`, `ready`, `answered`, `revealed`
- **Depends on:** None
- **Est:** 0.5h

---

#### T03 — Create Country Model
- **Description:** Create `Country` data class with JSON parsing
- **Files:** `lib/data/models/country.dart`
- **Acceptance Criteria:**
  - [ ] `Country` class with `name`, `iso2`, `iso3` fields
  - [ ] `Country.fromJson(Map<String, dynamic>)` factory
  - [ ] `flagUrl` getter returns lowercase ISO2 flag CDN URL
  - [ ] Handles missing/null fields gracefully
- **Depends on:** None
- **Est:** 0.5h

---

#### T04 — Create Question Model
- **Description:** Create `Question` data class
- **Files:** `lib/data/models/question.dart`
- **Acceptance Criteria:**
  - [ ] `Question` class with `correctCountry` (Country) and `options` (List<Country>)
  - [ ] `options` always contains exactly 4 unique countries
  - [ ] `options` includes the correct answer
- **Depends on:** T03
- **Est:** 0.5h

---

### Phase 2: Data Layer (Group B)

#### T05 — Create API Service
- **Description:** Create HTTP client wrapper for countries API
- **Files:** `lib/data/services/api_service.dart`
- **Acceptance Criteria:**
  - [ ] `ApiService.fetchCountries()` makes GET request to countries endpoint
  - [ ] 10-second timeout configured
  - [ ] Returns `List<Country>` on success
  - [ ] Throws descriptive exception on failure
  - [ ] Handles non-200 status codes
- **Depends on:** T01, T02, T03
- **Est:** 1h

---

#### T06 — Create Flag Image Service
- **Description:** Create service to build flag CDN URLs
- **Files:** `lib/data/services/flag_image_service.dart`
- **Acceptance Criteria:**
  - [ ] `FlagImageService.getFlagUrl(String iso2)` returns formatted URL
  - [ ] ISO2 is lowercased in URL
  - [ ] Returns `https://flagcdn.com/w320/{iso2}.png`
- **Depends on:** T02
- **Est:** 0.5h

---

#### T07 — Create Country Repository
- **Description:** Create repository for fetching countries and generating questions
- **Files:** `lib/data/repository/country_repository.dart`
- **Acceptance Criteria:**
  - [ ] `fetchCountries()` calls `ApiService` and returns `List<Country>`
  - [ ] `generateQuestion(Set<String> playedCodes)` filters out played countries
  - [ ] Returns `Question` with 4 unique options including correct answer
  - [ ] Shuffles options randomly
  - [ ] When pool < 4, clears played set and uses full list
- **Depends on:** T04, T05, T06
- **Est:** 1.5h

---

### Phase 3: ViewModel (Group C)

#### T08 — Create GameViewModel
- **Description:** Implement `GameViewModel` with all game state and actions
- **Files:** `lib/viewmodels/game_view_model.dart`
- **Acceptance Criteria:**
  - [ ] Extends `ChangeNotifier`
  - [ ] Holds: `_countries`, `_currentQuestion`, `_score`, `_attemptsRemaining`, `_currentAttempt`, `_gameState`, `_selectedAnswer`, `_wasCorrect`, `_playedIso2Codes`
  - [ ] `init()` fetches countries and generates first question
  - [ ] `answerQuestion(String)` — correct: award points (10/8/5), wrong: decrement attempts
  - [ ] `nextQuestion()` — reset attempts, generate new question excluding played
  - [ ] `resetGame()` — reset score, clear played codes, new question
  - [ ] Calls `notifyListeners()` on all state changes
- **Depends on:** T02, T07
- **Est:** 2h

---

#### T09 — Create App Theme
- **Description:** Create app theme, colors, and text styles
- **Files:** `lib/core/theme/app_theme.dart`
- **Acceptance Criteria:**
  - [ ] `AppTheme.light()` returns `ThemeData` with Indigo primary
  - [ ] Color constants: primary, correct, wrong, background, card
  - [ ] Text styles for score, question prompt, option buttons
- **Depends on:** None
- **Est:** 0.5h

---

#### T10 — Create Splash/Loading Screen
- **Description:** Create loading screen shown while fetching countries
- **Files:** `lib/views/screens/splash_screen.dart`
- **Acceptance Criteria:**
  - [ ] Shows `CircularProgressIndicator` centered
  - [ ] Shows "Loading countries..." text
  - [ ] Used when `GameState.loading`
- **Depends on:** T02
- **Est:** 0.5h

---

#### T11 — Create Flag Display Widget
- **Description:** Create widget to display flag images with loading/error states
- **Files:** `lib/views/widgets/flag_display.dart`
- **Acceptance Criteria:**
  - [ ] Uses `CachedNetworkImage` with flag URL
  - [ ] Shows `CircularProgressIndicator` while loading
  - [ ] Shows `Icons.flag_outlined` on error
  - [ ] Fixed aspect ratio container (16:9)
- **Depends on:** T01, T06
- **Est:** 1h

---

#### T12 — Create Answer Option Widget
- **Description:** Create single answer button widget
- **Files:** `lib/views/widgets/answer_option.dart`
- **Acceptance Criteria:**
  - [ ] Shows country name text
  - [ ] Default: white background, black text
  - [ ] Correct: green background, white text
  - [ ] Wrong: red background, white text
  - [ ] Disabled: greyed out, not tappable
  - [ ] Calls `onTap` callback with country name
- **Depends on:** T02, T09
- **Est:** 1h

---

### Phase 4: UI Assembly (Group D)

#### T13 — Create Score Board Widget
- **Description:** Create score display and attempt indicator
- **Files:**
  - `lib/views/widgets/score_board.dart`
  - `lib/views/widgets/attempt_indicator.dart`
- **Acceptance Criteria:**
  - [ ] `ScoreBoard` shows current score in AppBar
  - [ ] `AttemptIndicator` shows 3 dots (filled = remaining, empty = used)
  - [ ] Updates reactively via `Consumer<GameViewModel>`
- **Depends on:** T08, T09
- **Est:** 1h

---

#### T14 — Create Answer Options Grid
- **Description:** Create 2x2 grid of answer options
- **Files:** `lib/views/widgets/answer_options_grid.dart`
- **Acceptance Criteria:**
  - [ ] Renders 4 `AnswerOption` widgets in 2x2 `GridView`
  - [ ] Passes `onTap` callback to each option
  - [ ] Handles disabled state after answer
- **Depends on:** T08, T12
- **Est:** 1h

---

#### T15 — Create Game Screen
- **Description:** Assemble main game screen with all widgets
- **Files:** `lib/views/screens/game_screen.dart`
- **Acceptance Criteria:**
  - [ ] `Consumer<GameViewModel>` for reactive rebuilds
  - [ ] Shows `SplashScreen` when loading
  - [ ] Shows error state with retry on failure
  - [ ] Shows `FlagDisplay`, prompt text, `AttemptIndicator`, `AnswerOptionsGrid`
  - [ ] Handles answer tap → calls `answerQuestion`
  - [ ] Shows feedback overlay on answer
  - [ ] "Next" button appears after answer
- **Depends on:** T08, T10, T11, T12, T13, T14
- **Est:** 2h

---

#### T16 — Create Result Overlay Widget
- **Description:** Create correct/wrong feedback overlay
- **Files:** `lib/views/widgets/result_overlay.dart`
- **Acceptance Criteria:**
  - [ ] Shows "Correct! +10" or "Wrong!" message
  - [ ] Shows correct answer when all attempts exhausted
  - [ ] "Next Question" button
  - [ ] Auto-dismisses after 2 seconds (optional)
- **Depends on:** T08, T09
- **Est:** 1h

---

#### T17 — Wire Up App Entry Point
- **Description:** Configure `main.dart` and `app.dart` with Provider
- **Files:**
  - `lib/main.dart`
  - `lib/app.dart`
- **Acceptance Criteria:**
  - [ ] `MultiProvider` with `ChangeNotifierProvider<GameViewModel>`
  - [ ] `GameViewModel.init()` called on app start
  - [ ] `MaterialApp` with `AppTheme.light()`
  - [ ] `GameScreen` as home
  - [ ] App runs without errors
- **Depends on:** T08, T09, T15
- **Est:** 1h

---

### Phase 5: Testing & Polish (After Group D)

#### T18 — Unit Tests for Models and Repository
- **Description:** Write unit tests for `Country`, `Question`, `CountryRepository`
- **Files:**
  - `test/data/models/country_test.dart`
  - `test/data/models/question_test.dart`
  - `test/data/repository/country_repository_test.dart`
- **Acceptance Criteria:**
  - [ ] `Country.fromJson` parses valid JSON
  - [ ] `Country.fromJson` handles missing fields
  - [ ] `Country.flagUrl` returns correct URL
  - [ ] `generateQuestion` returns 4 unique options
  - [ ] `generateQuestion` excludes played countries
  - [ ] `generateQuestion` resets pool when < 4 available
- **Depends on:** T03, T04, T07
- **Est:** 2h

---

#### T19 — Unit Tests for GameViewModel
- **Description:** Write unit tests for `GameViewModel` logic
- **Files:** `test/viewmodels/game_view_model_test.dart`
- **Acceptance Criteria:**
  - [ ] `init()` loads countries and generates question
  - [ ] `answerQuestion` correct on 1st attempt → +10 points
  - [ ] `answerQuestion` correct on 2nd attempt → +8 points
  - [ ] `answerQuestion` correct on 3rd attempt → +5 points
  - [ ] `answerQuestion` wrong 3 times → 0 points, correct revealed
  - [ ] `nextQuestion` resets attempts and generates new question
  - [ ] `resetGame` resets score and played codes
  - [ ] Played ISO2 codes are tracked and excluded
- **Depends on:** T08
- **Est:** 2h

---

#### T20 — Widget Tests
- **Description:** Write widget tests for `GameScreen` and components
- **Files:**
  - `test/views/screens/game_screen_test.dart`
  - `test/views/widgets/flag_display_test.dart`
  - `test/views/widgets/answer_option_test.dart`
- **Acceptance Criteria:**
  - [ ] `GameScreen` renders flag, 4 options, score
  - [ ] Tapping correct option updates score
  - [ ] Tapping wrong option shows feedback
  - [ ] Exhausting attempts reveals correct answer
  - [ ] `FlagDisplay` shows loading placeholder
  - [ ] `AnswerOption` shows correct colors for states
- **Depends on:** T15, T16
- **Est:** 2h

---

#### T21 — Integration Test
- **Description:** Write end-to-end integration test
- **Files:** `integration_test/app_test.dart`
- **Acceptance Criteria:**
  - [ ] App launches and loads countries
  - [ ] Full round: answer → feedback → next question
  - [ ] Score accumulates correctly over multiple rounds
  - [ ] No duplicate countries in a session
- **Depends on:** T17, T18, T19, T20
- **Est:** 2h

---

### Phase 6: Enhancements (Optional — After T21)

#### T22 — Add Animations
- **Description:** Add transitions and feedback animations
- **Files:** Various widget files
- **Acceptance Criteria:**
  - [ ] Correct answer: green flash animation
  - [ ] Wrong answer: red shake animation
  - [ ] Question transition: fade/slide
  - [ ] Score increment: count-up animation
- **Depends on:** T21
- **Est:** 2h

---

#### T23 — Persist High Score
- **Description:** Save high score with SharedPreferences
- **Files:**
  - `lib/data/services/storage_service.dart`
  - `lib/viewmodels/game_view_model.dart`
- **Acceptance Criteria:**
  - [ ] High score saved on game over
  - [ ] High score loaded on app start
  - [ ] "New High Score!" celebration
- **Depends on:** T21
- **Est:** 1h

---

#### T24 — Add Difficulty Levels
- **Description:** Add easy/medium/hard modes
- **Files:**
  - `lib/core/constants/app_constants.dart`
  - `lib/viewmodels/game_view_model.dart`
  - `lib/views/screens/game_screen.dart`
- **Acceptance Criteria:**
  - [ ] Easy: 4 options, 3 attempts
  - [ ] Medium: 6 options, 2 attempts
  - [ ] Hard: 8 options, 1 attempt
  - [ ] Difficulty selector on start screen
- **Depends on:** T21
- **Est:** 3h

---

### Ticket Summary

| Ticket | Title | Phase | Depends On | Est | Parallel Group |
|--------|-------|-------|------------|-----|----------------|
| T01 | Add Project Dependencies | 1 | None | 0.5h | A |
| T02 | Create Core Constants and Enums | 1 | None | 0.5h | A |
| T03 | Create Country Model | 1 | None | 0.5h | A |
| T04 | Create Question Model | 1 | T03 | 0.5h | A |
| T05 | Create API Service | 2 | T01, T02, T03 | 1h | B |
| T06 | Create Flag Image Service | 2 | T02 | 0.5h | B |
| T07 | Create Country Repository | 2 | T04, T05, T06 | 1.5h | B |
| T08 | Create GameViewModel | 3 | T02, T07 | 2h | C |
| T09 | Create App Theme | 3 | None | 0.5h | C |
| T10 | Create Splash/Loading Screen | 3 | T02 | 0.5h | C |
| T11 | Create Flag Display Widget | 3 | T01, T06 | 1h | C |
| T12 | Create Answer Option Widget | 3 | T02, T09 | 1h | C |
| T13 | Create Score Board Widget | 4 | T08, T09 | 1h | D |
| T14 | Create Answer Options Grid | 4 | T08, T12 | 1h | D |
| T15 | Create Game Screen | 4 | T08, T10, T11, T12, T13, T14 | 2h | D |
| T16 | Create Result Overlay Widget | 4 | T08, T09 | 1h | D |
| T17 | Wire Up App Entry Point | 4 | T08, T09, T15 | 1h | D |
| T18 | Unit Tests for Models and Repository | 5 | T03, T04, T07 | 2h | — |
| T19 | Unit Tests for GameViewModel | 5 | T08 | 2h | — |
| T20 | Widget Tests | 5 | T15, T16 | 2h | — |
| T21 | Integration Test | 5 | T17, T18, T19, T20 | 2h | — |
| T22 | Add Animations | 6 | T21 | 2h | — |
| T23 | Persist High Score | 6 | T21 | 1h | — |
| T24 | Add Difficulty Levels | 6 | T21 | 3h | — |

**Total estimated effort:** ~30 hours

---

*Document created: 2026-09-28*
*Project: country_trivia (Flutter)*
