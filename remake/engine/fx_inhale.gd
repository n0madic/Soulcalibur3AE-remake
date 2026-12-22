class_name FxInhale
extends FxTask
## Command 5019's 'inhaleM' (B03 FUN_002e6798, FUN_002f8b60, FUN_002f8c78, FUN_002f8d18, FUN_002f8dc8; [C code]), in the side's group: Abyss's standing
## inhale (InhaleFx) with a life and a block of the command's.  Its particles (Swirl) are a task of the shared group, which ends once
## the master has and none is awake.

const COUNT := 20
const DEPTH := 1.01

var life := 0.0                           # +0xd0
var swirl: Swirl


func _init(frames: float, particles: Swirl) -> void:
	life = frames
	swirl = particles


func start(host: CommandFx) -> void:
	swirl.fx.centre = swirl.place()
	host.add(swirl)


func step(_host: CommandFx, dt: float) -> void:
	swirl.fx.pulse()
	if 0.0 <= life:
		life -= dt
		dead = life < 0.0


func stop(_host: CommandFx) -> void:
	swirl.fx.master = false


## The block's matrix with flag 4: its x from the point `from` to `to`; the pitch's far side is the whole distance [sic].
static func facing(from: Vector3, to: Vector3) -> Basis:
	var d := to - from
	return Basis(Vector3.UP, atan2(d.x, d.z) - PI * 0.5) * Basis(Vector3.BACK, atan2(d.y, d.length()))


class Swirl extends FxTask:
	var bone: Callable                      # () -> Transform3D
	var shown: Callable                     # () -> bool: the fighter drawn
	var fx: InhaleFx
	var blend := FxDraw.ADD

	func _init(at: Callable, visible: Callable, rng: GameRng) -> void:
		bone = at
		shown = visible
		fx = InhaleFx.new(rng, FxInhale.COUNT)
		fx.follow = false

	func place() -> Vector3:
		return (bone.call() as Transform3D).origin

	func step(_host: CommandFx, _dt: float) -> void:
		dead = not fx.swirl(place())

	func draw(out: FxDraw) -> void:
		if shown.is_valid() and not shown.call():
			return
		for p: Dictionary in fx.parts:
			if p.awake:
				out.sprite(InhaleFx.SPRITE, blend, p.pos, Vector2.ONE * (fx.size * 0.5), Color(fx.colour.r, fx.colour.g, fx.colour.b, p.alpha),
						FxInhale.DEPTH, 0.0, FxDraw.WHOLE, 0, 0, false)
