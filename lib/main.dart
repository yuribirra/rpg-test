import 'dart:math';
import 'dart:async' as async;

import 'package:flame/collisions.dart';
import 'package:flame/components.dart';
import 'package:flame/events.dart';
import 'package:flame/game.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(const TickUpApp());
}

class TickUpApp extends StatefulWidget {
  const TickUpApp({super.key});

  @override
  State<TickUpApp> createState() => _TickUpAppState();
}

class _TickUpAppState extends State<TickUpApp> {
  // IMPORTANTISSIMO: creato UNA volta sola, non dentro build (evita il loop/ancestor crash)
  final FocusNode _gameFocusNode = FocusNode(debugLabel: 'TickUpGameFocus');

  late final TickUpGame _game = TickUpGame(gameFocusNode: _gameFocusNode);

  @override
  void dispose() {
    _gameFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: GameWidget<TickUpGame>(
          game: _game,
          focusNode: _gameFocusNode,
          autofocus: true,
          overlayBuilderMap: {
            PuzzleOverlay.overlayId: (context, game) => PuzzleOverlay(game: game),
            GameOverOverlay.overlayId: (context, game) => GameOverOverlay(game: game),
          },
        ),
      ),
    );
  }
}

enum PuzzleType { math, wires, memory }

class TickUpGame extends FlameGame with HasCollisionDetection, KeyboardEvents {
  TickUpGame({required this.gameFocusNode});
  @override
 Future<void> onLoad() async {
 debugMode = true;
  await super.onLoad();

  // 🔥 PRECARICA TUTTE LE IMMAGINI DEL PLAYER
  await images.loadAll([
  'player/walk/walk_down1.png',
  'player/walk/walk_down2.png',
  'player/walk/walk_down3.png',
  'player/walk/walk_down4.png',

  'player/walk/walk_up1.png',
  'player/walk/walk_up2.png',
  'player/walk/walk_up3.png',
  'player/walk/walk_up4.png',

  'player/walk/walk_left1.png',
  'player/walk/walk_left2.png',
  'player/walk/walk_left3.png',
  'player/walk/walk_left4.png',

  'player/walk/walk_right1.png',
  'player/walk/walk_right2.png',
  'player/walk/walk_right3.png',
  'player/walk/walk_right4.png',
 ]);
 // INIZIALIZZA PLAYER (PRIMA DI QUALSIASI update)
 player = Player(position: Vector2(240, 240));
 await add(player);

 // UI (posizioni diverse così non si sovrappongono)
 scoreText = TextComponent(text: 'SCORE: $score')
  ..position = Vector2(10, 10)
  ..priority = 999;
 await add(scoreText);

 hpText = TextComponent(text: 'HP: $hp/$maxHp')
  ..position = Vector2(10, 30)
  ..priority = 999;
 await add(hpText);

 timeText = TextComponent(text: 'TIME: ${_timeLeft.ceil()}')
  ..position = Vector2(10, 50)
  ..priority = 999;
 await add(timeText);
}

  // Config
  static const int maxHp = 4;
  static const int matchSecondsTotal = 90;

  final FocusNode gameFocusNode;

  final Random _rng = Random();

  // Player / stato
  late final Player player;
  int score = 0;
  int hp = maxHp;

  // UI
  late final TextComponent scoreText;
  late final TextComponent hpText;
  late final TextComponent timeText;
  late final TextComponent hintText;

  // Match timer (usa dt, non Timer.periodic)
  double _timeLeft = matchSecondsTotal.toDouble();

  // Stato gioco
  bool isGameOver = false;

  // Input
  final Set<LogicalKeyboardKey> _keys = <LogicalKeyboardKey>{};
  bool _shootPressed = false;

  // Freeze durante puzzle
  bool isPuzzleOpen = false;

  // Spawners (dt-based)
  double _ticketSpawnAcc = 0;
  double _heartSpawnAcc = 0;
  double _zombieSpawnAcc = 0;
  double _crateSpawnAcc = 0;

  // Spawn config
  double _ticketSpawnEvery = 2.2; // sec
  double _heartSpawnEvery = 10.0; // sec
  double _zombieSpawnEvery = 1.6; // sec
  double _crateSpawnEvery = 6.0; // sec

  // Puzzle attivo
  PuzzleType? activePuzzleType;
  MathPuzzleData? activeMath;
  WiresPuzzleData? activeWires;
  MemoryPuzzleData? activeMemory;
  Crate? _activeCrate;

  // timer puzzle (5 sec)
  double _puzzleTimeLeft = 0;
  double get puzzleTimeLeft => _puzzleTimeLeft;
  double get puzzleTimeTotal => 15.0; // (opzionale) se vuoi anche il totale

  // Per restart pulito: tracciamo cose spawnate
  final List<Component> _spawned = [];

  

  void requestGameFocus() {
    // IMPORTANTISSIMO: riprende i comandi dopo overlay/puzzle
    if (gameFocusNode.canRequestFocus) {
      gameFocusNode.requestFocus();
    }
  }

  // ----------------------------
  // UPDATE LOOP
  // ----------------------------
  @override
  void update(double dt) {
    super.update(dt);

    if (isGameOver) return;

    // Se puzzle aperto: FERMA match time + spawner + danni + zombie, tutto fermo
    if (isPuzzleOpen) {
      _puzzleTimeLeft -= dt;
      if (_puzzleTimeLeft <= 0) {
        // tempo scaduto => fail
        _closePuzzle(success: false, timeOut: true);
      }
      return;
    }

    // Match timer
    _timeLeft -= dt;
    if (_timeLeft <= 0) {
      _timeLeft = 0;
      _updateTimeUI();
      gameOver();
      return;
    }
    _updateTimeUI();

    // Movimento
    _applyMovement();

    // Spawns
    _ticketSpawnAcc += dt;
    _heartSpawnAcc += dt;
    _zombieSpawnAcc += dt;
    _crateSpawnAcc += dt;

    if (_ticketSpawnAcc >= _ticketSpawnEvery) {
      _ticketSpawnAcc = 0;
      _ticketSpawnEvery = 1.5 + _rng.nextDouble() * 1.4;
      _spawnTicket();
    }

    if (_heartSpawnAcc >= _heartSpawnEvery) {
      _heartSpawnAcc = 0;
      _heartSpawnEvery = 8 + _rng.nextDouble() * 8;
      _spawnHeart();
    }

    if (_zombieSpawnAcc >= _zombieSpawnEvery) {
      _zombieSpawnAcc = 0;
      _zombieSpawnEvery = 1.0 + _rng.nextDouble() * 1.2;
      _spawnZombie();
    }

    if (_crateSpawnAcc >= _crateSpawnEvery) {
      _crateSpawnAcc = 0;
      _crateSpawnEvery = 5 + _rng.nextDouble() * 5;
      _spawnCrate();
    }
  }

  void _updateTimeUI() {
  try {
  timeText.text = 'TIME: ${_timeLeft.ceil()}';
 } catch (_) {
  return; // timeText non è ancora pronto
 }
}

  void _applyMovement() {
    final left = _keys.contains(LogicalKeyboardKey.keyA) || _keys.contains(LogicalKeyboardKey.arrowLeft);
    final right = _keys.contains(LogicalKeyboardKey.keyD) || _keys.contains(LogicalKeyboardKey.arrowRight);
    final up = _keys.contains(LogicalKeyboardKey.keyW) || _keys.contains(LogicalKeyboardKey.arrowUp);
    final down = _keys.contains(LogicalKeyboardKey.keyS) || _keys.contains(LogicalKeyboardKey.arrowDown);

    player.direction = Vector2(
      (right ? 1 : 0) - (left ? 1 : 0),
      (down ? 1 : 0) - (up ? 1 : 0),
    );

    player.weaponActive = _shootPressed;
  }

  // ----------------------------
  // INPUT (KeyboardEvents)
  // ----------------------------
  @override
  KeyEventResult onKeyEvent(KeyEvent event, Set<LogicalKeyboardKey> keysPressed) {
    // copia set (così resta aggiornato)
    _keys
      ..clear()
      ..addAll(keysPressed);

    if (isGameOver) {
      if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.keyN) {
        restart();
        return KeyEventResult.handled;
      }
      return KeyEventResult.handled;
    }

    // mentre puzzle aperto: niente comandi al gioco
    if (isPuzzleOpen) {
      return KeyEventResult.handled;
    }

    // P: arma (tieni premuto)
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.keyP) {
      _shootPressed = true;
    }
    if (event is KeyUpEvent && event.logicalKey == LogicalKeyboardKey.keyP) {
      _shootPressed = false;
    }

    // E: apri cassa vicina
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.keyE) {
      final crate = _findNearbyCrate();
      if (crate != null) {
        openCratePuzzle(crate);
      }
    }

    return KeyEventResult.handled;
  }

  Crate? _findNearbyCrate() {
    // trova la prima cassa abbastanza vicina
    for (final c in children.whereType<Crate>()) {
      if (c.isRemoved) continue;
      if (c.position.distanceTo(player.position) < 60) return c;
    }
    return null;
  }

  // ----------------------------
  // GAME LOGIC
  // ----------------------------
  void addScore(int points) {
    score += points;
    scoreText.text = 'SCORE: $score';
  }

  void heal(int amount) {
    if (isGameOver) return;
    hp = min(maxHp, hp + amount);
    hpText.text = 'HP: $hp/$maxHp';
  }

  void takeDamage(int amount) {
    if (isGameOver) return;
    if (isPuzzleOpen) return; // durante puzzle non prendi danno

    hp -= amount;
    if (hp < 0) hp = 0;
    hpText.text = 'HP: $hp/$maxHp';

    if (hp <= 0) {
      gameOver();
    }
  }

  void gameOver() {
    if (isGameOver) return;
    isGameOver = true;
    overlays.add(GameOverOverlay.overlayId);
  }

  void restart() {
    overlays.remove(GameOverOverlay.overlayId);
    overlays.remove(PuzzleOverlay.overlayId);

    isGameOver = false;
    isPuzzleOpen = false;

    score = 0;
    hp = maxHp;
    _timeLeft = matchSecondsTotal.toDouble();
    _puzzleTimeLeft = 0;

    scoreText.text = 'SCORE: 0';
    hpText.text = 'HP: $hp/$maxHp';
    timeText.text = 'TIME: ${_timeLeft.ceil()}';

    // reset player
    player.position = Vector2(240, 240);
    player.direction = Vector2.zero();
    player.weaponActive = false;

    // rimuovi spawnati
    for (final c in List<Component>.from(_spawned)) {
      c.removeFromParent();
    }
    _spawned.clear();

    // reset accumulator
    _ticketSpawnAcc = 0;
    _heartSpawnAcc = 0;
    _zombieSpawnAcc = 0;
    _crateSpawnAcc = 0;

    // respawn iniziali
    _spawnTicket();
    _spawnZombie();
    _spawnCrate();
    _spawnHeart();

    requestGameFocus();
  }

  // ----------------------------
  // SPAWNERS
  // ----------------------------
  void _spawnTicket() {
    final pos = _randomWorldPos();
    final t = Ticket(position: pos, size: Vector2(18, 18));
    add(t);
    _spawned.add(t);
  }

  void _spawnHeart() {
    final pos = _randomWorldPos();
    final h = Heart(position: pos, size: Vector2(16, 16));
    add(h);
    _spawned.add(h);
  }

  void _spawnZombie() {
    final pos = _randomEdgePos();
    final z = Zombie(position: pos, size: Vector2(28, 28));
    add(z);
    _spawned.add(z);
  }

  void _spawnCrate() {
    final pos = _randomWorldPos();
    final c = Crate(position: pos, size: Vector2(26, 26));
    add(c);
    _spawned.add(c);
  }

  Vector2 _randomWorldPos() {
    final s = size;
    if (s.x < 200 || s.y < 200) return Vector2(240, 240);
    const margin = 40.0;
    final x = margin + _rng.nextDouble() * (s.x - 2 * margin);
    final y = margin + _rng.nextDouble() * (s.y - 2 * margin);
    return Vector2(x, y);
  }

  Vector2 _randomEdgePos() {
    final s = size;
    if (s.x < 200 || s.y < 200) return Vector2(50, 50);

    const margin = 20.0;
    final edge = _rng.nextInt(4);
    double x = margin;
    double y = margin;

    switch (edge) {
      case 0: // top
        x = margin + _rng.nextDouble() * (s.x - 2 * margin);
        y = margin;
        break;
      case 1: // bottom
        x = margin + _rng.nextDouble() * (s.x - 2 * margin);
        y = s.y - margin;
        break;
      case 2: // left
        x = margin;
        y = margin + _rng.nextDouble() * (s.y - 2 * margin);
        break;
      default: // right
        x = s.x - margin;
        y = margin + _rng.nextDouble() * (s.y - 2 * margin);
        break;
    }
    return Vector2(x, y);
  }

  // ----------------------------
  // CRATE + PUZZLES
  // ----------------------------
  void openCratePuzzle(Crate crate) {
    if (isGameOver) return;
    if (isPuzzleOpen) return;
    _activeCrate = crate;

    // scegli tipo puzzle random
    final typeIndex = _rng.nextInt(3);
    final type = PuzzleType.values[typeIndex];

    activePuzzleType = type;
    activeMath = null;
    activeWires = null;
    activeMemory = null;

    if (type == PuzzleType.math) {
      activeMath = MathPuzzleData.generate(_rng);
    } else if (type == PuzzleType.wires) {
      activeWires = WiresPuzzleData.generate(_rng);
    } else {
      activeMemory = MemoryPuzzleData.generate(_rng);
    }

    // 5 secondi per rispondere
    _puzzleTimeLeft = 15.0;

    // freeze
    isPuzzleOpen = true;

    // mostra overlay
    overlays.add(PuzzleOverlay.overlayId);
  }

  void submitPuzzleAnswer({required bool success}) {
    _closePuzzle(success: success, timeOut: false);
  }

  void _closePuzzle({required bool success, required bool timeOut}) {
    overlays.remove(PuzzleOverlay.overlayId);
      // rimuovi la cassa usata (successo o fallimento)
  if (_activeCrate != null && !_activeCrate!.isRemoved) {
    _activeCrate!.removeFromParent();
    _activeCrate = null;
  }

    // reward/punish
    if (success) {
      addScore(10);
      // premio piccolo: cura 1/4
      heal(1);
    } else {
      // fallimento: danno 1
      takeDamage(1);
    }

    // pulisci puzzle
    activePuzzleType = null;
    activeMath = null;
    activeWires = null;
    activeMemory = null;

    isPuzzleOpen = false;

    // IMPORTANTISSIMO: riprendi focus (se no dopo overlay non cammina)
    requestGameFocus();
  }
}

// ----------------------------
// COMPONENTS
// ----------------------------
class Player extends SpriteAnimationComponent
    with CollisionCallbacks, HasGameRef<TickUpGame> {
      late SpriteAnimation walkDown;
      late SpriteAnimation walkUp;
      late SpriteAnimation walkLeft;
      late SpriteAnimation walkRight;
  Player({required Vector2 position})
    : super(
        position: position,
        size: Vector2.all(160),
        anchor: Anchor.center,
      );
      @override
    Future<void> onLoad() async {
    await super.onLoad();

    walkDown  = await loadAnim('walk_down');
    walkUp    = await loadAnim('walk_up');
    walkLeft  = await loadAnim('walk_left');
    walkRight = await loadAnim('walk_right');

    animation = walkDown;

    add(
     RectangleHitbox(
      size: Vector2(28, 34),
      position: Vector2(size.x / 2, size.y / 2),
      anchor: Anchor.center,
       ),
     );
    }
    

   Vector2 direction = Vector2.zero();
   final double speed = 220;

   bool weaponActive = false; 

   Future<SpriteAnimation> loadAnim(String prefix) async {
   final sprites = <Sprite>[];
   for (var i = 1; i <= 4; i++) {
   sprites.add(Sprite(await game.images.load('player/walk/$prefix$i.png')));
  }
  return SpriteAnimation.spriteList(sprites, stepTime: 0.15);
}



  @override
  void update(double dt) {
    super.update(dt);

    if (gameRef.isGameOver) return;
    if (gameRef.isPuzzleOpen) return;

    if (direction.length2 > 0) {
      final move = direction.normalized() * speed * dt;
      position += move;
    }

    // arma attiva: se zombie vicino, “uccidi”
    if (weaponActive) {
      for (final z in gameRef.children.whereType<Zombie>()) {
        if (z.isRemoved) continue;
        if (z.position.distanceTo(position) < 55) {
          z.removeFromParent();
          gameRef.addScore(2);
        }
      }
    }
  }
}

class Zombie extends RectangleComponent with CollisionCallbacks, HasGameRef<TickUpGame> {
  Zombie({required super.position, required super.size})
      : super(
          paint: Paint()..color = const Color(0xFFE57373),
          anchor: Anchor.center,
        );

  final double speed = 120;

  bool _didHitPlayer = false;

  @override
  Future<void> onLoad() async {
    add(RectangleHitbox());
  }

  @override
  void update(double dt) {
    super.update(dt);

    if (gameRef.isGameOver) return;
    if (gameRef.isPuzzleOpen) return; // freeze durante puzzle

    final toPlayer = gameRef.player.position - position;
    if (toPlayer.length2 > 1) {
      position += toPlayer.normalized() * speed * dt;
    }
  }

  @override
  void onCollisionStart(Set<Vector2> intersectionPoints, PositionComponent other) {
    super.onCollisionStart(intersectionPoints, other);

    if (gameRef.isGameOver) return;
    if (gameRef.isPuzzleOpen) return;

    if (other is Player) {
  if (_didHitPlayer) return; // evita 100 hit di fila
  _didHitPlayer = true;

  gameRef.takeDamage(1);
    }
  }
}

class Ticket extends RectangleComponent with CollisionCallbacks, HasGameRef<TickUpGame> {
  Ticket({required super.position, required super.size})
      : super(
          paint: Paint()..color = const Color(0xFFFFF176),
          anchor: Anchor.center,
        );

  @override
  Future<void> onLoad() async {
    add(RectangleHitbox());
  }

  @override
  void onCollisionStart(Set<Vector2> intersectionPoints, PositionComponent other) {
    super.onCollisionStart(intersectionPoints, other);
    if (other is Player) {
      gameRef.addScore(1);
      removeFromParent();
    }
  }
}

class Heart extends RectangleComponent with CollisionCallbacks, HasGameRef<TickUpGame> {
  Heart({required super.position, required super.size})
      : super(
          paint: Paint()..color = const Color(0xFF81C784),
          anchor: Anchor.center,
        );

  @override
  Future<void> onLoad() async {
    add(RectangleHitbox());
  }

  @override
  void onCollisionStart(Set<Vector2> intersectionPoints, PositionComponent other) {
    super.onCollisionStart(intersectionPoints, other);
    if (other is Player) {
      gameRef.heal(1);
      removeFromParent();
    }
  }
}

class Crate extends RectangleComponent with CollisionCallbacks, HasGameRef<TickUpGame> {
  Crate({required super.position, required super.size})
      : super(
          paint: Paint()..color = const Color(0xFFBCAAA4),
          anchor: Anchor.center,
        );

  @override
  Future<void> onLoad() async {
    add(RectangleHitbox());
  }
}

// ----------------------------
// OVERLAYS
// ----------------------------
class GameOverOverlay extends StatelessWidget {
  const GameOverOverlay({super.key, required this.game});

  static const overlayId = 'game_over';
  final TickUpGame game;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 320,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.75),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('GAME OVER', style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text('SCORE: ${game.score}', style: const TextStyle(color: Colors.white70, fontSize: 18)),
            const SizedBox(height: 12),
            const Text('Premi N per restart', style: TextStyle(color: Colors.white54)),
          ],
        ),
      ),
    );
  }
}

class PuzzleOverlay extends StatefulWidget {
  const PuzzleOverlay({super.key, required this.game});

  static const overlayId = 'puzzle_overlay';
  final TickUpGame game;

  @override
  State<PuzzleOverlay> createState() => _PuzzleOverlayState();
}

class _PuzzleOverlayState extends State<PuzzleOverlay> {
  final TextEditingController _answer = TextEditingController();

  // wires
  String? _wireLeftSelected;
  final Map<String, String> _wireConnections = {};

  // memory
  int? _memoryChoice;

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.game;
    final type = g.activePuzzleType;

    if (type == null) return const SizedBox.shrink();

    return Center(
      child: Container(
        width: 520,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.85),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // header + timer
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'PUZZLE: ${type.name.toUpperCase()}',
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                ),
                PuzzleTimerBadge(game: g),
              ],
            ),
            const SizedBox(height: 14),
            if (type == PuzzleType.math) _buildMath(g),
            if (type == PuzzleType.wires) _buildWires(g),
            if (type == PuzzleType.memory) _buildMemory(g),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      // chiusura = FAIL (così non barano)
                      g.submitPuzzleAnswer(success: false);
                    },
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent.withOpacity(0.9)),
                    child: const Text('CHIUDI (FAIL)'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMath(TickUpGame g) {
    final data = g.activeMath!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          data.question,
          style: const TextStyle(color: Colors.white, fontSize: 20),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _answer,
          keyboardType: TextInputType.number,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Risposta...',
            hintStyle: TextStyle(color: Colors.white38),
            enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
            focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white54)),
          ),
          onSubmitted: (_) => _submitMath(g),
        ),
        const SizedBox(height: 10),
        ElevatedButton(
          onPressed: () => _submitMath(g),
          child: const Text('CONFERMA'),
        ),
      ],
    );
  }

  void _submitMath(TickUpGame g) {
    final data = g.activeMath!;
    final raw = _answer.text.trim();
    final val = int.tryParse(raw);
    final ok = (val != null && val == data.answer);
    g.submitPuzzleAnswer(success: ok);
  }

  Widget _buildWires(TickUpGame g) {
    final data = g.activeWires!;
    final left = data.leftColors;
    final right = data.rightColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Collega i cavi: scegli un colore a sinistra e abbinalo a destra.\nDevi fare TUTTI corretti.',
          style: TextStyle(color: Colors.white70),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Column(
                children: [
                  const Text('SINISTRA', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  for (final c in left)
                    ListTile(
                      title: Text(c, style: const TextStyle(color: Colors.white)),
                      trailing: _wireLeftSelected == c ? const Icon(Icons.check, color: Colors.white) : null,
                      onTap: () => setState(() => _wireLeftSelected = c),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                children: [
                  const Text('DESTRA', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  for (final c in right)
                    ListTile(
                      title: Text(c, style: const TextStyle(color: Colors.white)),
                      subtitle: Text(
                        _wireConnections.entries.where((e) => e.value == c).map((e) => e.key).join(', '),
                        style: const TextStyle(color: Colors.white38),
                      ),
                      onTap: () {
                        if (_wireLeftSelected == null) return;
                        setState(() {
                          _wireConnections[_wireLeftSelected!] = c;
                          _wireLeftSelected = null;
                        });
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ElevatedButton(
          onPressed: () {
            final ok = data.isCorrect(_wireConnections);
            g.submitPuzzleAnswer(success: ok);
          },
          child: const Text('CONFERMA'),
        ),
      ],
    );
  }

  Widget _buildMemory(TickUpGame g) {
    final data = g.activeMemory!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Memory rapido: scegli la sequenza corretta (1 sola è giusta).',
          style: TextStyle(color: Colors.white70),
        ),
        const SizedBox(height: 10),
        for (int i = 0; i < data.options.length; i++)
          RadioListTile<int>(
            value: i,
            groupValue: _memoryChoice,
            onChanged: (v) => setState(() => _memoryChoice = v),
            title: Text(data.options[i], style: const TextStyle(color: Colors.white)),
            activeColor: Colors.white,
          ),
        const SizedBox(height: 10),
        ElevatedButton(
          onPressed: () {
            final ok = (_memoryChoice != null && _memoryChoice == data.correctIndex);
            g.submitPuzzleAnswer(success: ok);
          },
          child: const Text('CONFERMA'),
        ),
      ],
    );
  }
}


class PuzzleTimerBadge extends StatefulWidget {
  const PuzzleTimerBadge({super.key, required this.game});

  final TickUpGame game;

  @override
  State<PuzzleTimerBadge> createState() => _PuzzleTimerBadgeState();
}

class _PuzzleTimerBadgeState extends State<PuzzleTimerBadge> {
  async.Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = async.Timer.periodic(
      const Duration(milliseconds: 200),
      (_) {
        if (!mounted) return;
        if (!widget.game.isPuzzleOpen) return;
        setState(() {});
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seconds = widget.game.puzzleTimeLeft.ceil();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white10,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white24),
      ),
      child: Text(
        'TIMER: ${seconds}s',
        style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold),
      ),
    );
  }
}

// ----------------------------
// PUZZLE DATA
// ----------------------------
class MathPuzzleData {
  MathPuzzleData({required this.question, required this.answer});

  final String question;
  final int answer;

  static MathPuzzleData generate(Random rng) {
    final a = 2 + rng.nextInt(9);
    final b = 2 + rng.nextInt(9);

    final pick = rng.nextInt(2);
    if (pick == 0) {
      


  

      return MathPuzzleData(question: '$a × $b = ?', answer: a * b);
    } else {
      // divisione “pulita”
      final prod = a * b;
      return MathPuzzleData(question: '$prod ÷ $a = ?', answer: b);
    }
  }
}

class WiresPuzzleData {
  WiresPuzzleData({required this.leftColors, required this.rightColors, required this.solution});

  final List<String> leftColors;
  final List<String> rightColors;
  final Map<String, String> solution;

  static WiresPuzzleData generate(Random rng) {
    final base = ['ROSSO', 'BLU', 'GIALLO', 'VERDE'];
    base.shuffle(rng);
    final left = base.take(3).toList();

    final right = List<String>.from(left);
    right.shuffle(rng);

    final sol = <String, String>{};
    for (int i = 0; i < left.length; i++) {
      sol[left[i]] = right[i];
    }

    return WiresPuzzleData(leftColors: left, rightColors: right, solution: sol);
  }

  bool isCorrect(Map<String, String> user) {
    if (user.length != solution.length) return false;
    for (final e in solution.entries) {
      if (user[e.key] != e.value) return false;
    }
    return true;
  }
}

class MemoryPuzzleData {
  MemoryPuzzleData({required this.options, required this.correctIndex});

  final List<String> options;
  final int correctIndex;

  static MemoryPuzzleData generate(Random rng) {
    // Semplice (poi lo rendiamo “vero memory” con carte)
    final pool = ['A-B-C', 'B-C-A', 'C-A-B', 'A-C-B'];
    pool.shuffle(rng);
    final correct = rng.nextInt(3);
    final opts = pool.take(3).toList();
    return MemoryPuzzleData(options: opts, correctIndex: correct % opts.length);
  }
}