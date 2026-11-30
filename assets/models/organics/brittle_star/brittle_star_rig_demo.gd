class_name BrittleStarRigDemo
extends Node3D
## Review demo for the rigged brittle star: it lies on the floor grid flexing its arms, then creeps a short way and
## back. Keys: 1, 2, 3 set the crawl amount to still, slow and full. Camera keys come from DemoCamera.

## Crawl (0..1) for each of the keys 1, 2, 3.
const CRAWLS: Dictionary = {KEY_1: 0.0, KEY_2: 0.5, KEY_3: 1.0}
## Seconds of flexing in place before the creep starts.
const FLEX_SECONDS: float = 4.0
## How far (m) the star creeps from where it started before it turns round.
const CREEP_DISTANCE: float = 0.04

@onready var crawler: SeaStarCrawler = $BrittleStarCrawler as SeaStarCrawler

var _elapsed: float = 0.0
var _auto: bool = true
var _origin: Vector3 = Vector3.ZERO
var _outward: Vector3 = Vector3.BACK  ## world-plane direction of the outbound leg
var _returning: bool = false


func _ready() -> void:
	_origin = crawler.position
	crawler.set_crawl(0.0)
	if crawler.ready_ok:
		_outward = crawler.transform.basis.orthonormalized() * crawler.heading()


func _process(delta: float) -> void:
	if _auto:
		_elapsed += delta
		if _elapsed >= FLEX_SECONDS:
			_auto = false
			crawler.set_crawl(crawl_for_key(KEY_2))
	_turn_if_due()


## Flip the star round at the far end of the creep and again when it is home.
func _turn_if_due() -> void:
	var along: float = (crawler.position - _origin).dot(_outward)
	if not _returning and along >= CREEP_DISTANCE:
		_returning = true
		crawler.rotate_y(PI)
	elif _returning and along <= 0.0:
		_returning = false
		crawler.rotate_y(PI)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k: InputEventKey = event as InputEventKey
		if k.pressed and not k.echo:
			handle_key(k.keycode)


## Apply a key. Returns true when the key was one of ours.
func handle_key(keycode: Key) -> bool:
	if CRAWLS.has(keycode):
		_auto = false
		crawler.set_crawl(crawl_for_key(keycode))
		return true
	return false


## Crawl amount for key 1, 2 or 3; -1 for any other key.
static func crawl_for_key(keycode: Key) -> float:
	return float(CRAWLS[keycode]) if CRAWLS.has(keycode) else -1.0
