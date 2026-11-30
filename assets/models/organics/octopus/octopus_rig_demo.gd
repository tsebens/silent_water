class_name OctopusRigDemo
extends Node3D
## Review demo for the rigged octopus: it idles with arms flowing and the mantle breathing, then crawls a short way
## forward, idles, turns round, crawls back and loops. Keys: 1, 2, 3 set the crawl amount to low, medium and high.
## Camera keys come from DemoCamera.

## Crawl amount (0..1) for each of the keys 1, 2, 3.
const CRAWLS: Dictionary = {KEY_1: 0.3, KEY_2: 0.6, KEY_3: 1.0}
## How far (m) the octopus crawls before it stops and turns round.
const PATH_LENGTH: float = 0.2
## Metres per second it travels at crawl 1; it scales with the crawl amount.
const GROUND_SPEED: float = 0.04
## Seconds it idles at each end of the path (and at the start).
const PAUSE_SECONDS: float = 3.0

@onready var octopus: Node3D = $Octopus as Node3D
@onready var mover: OctopusMover = OctopusMover.attach(octopus)

var _origin: Vector3 = Vector3.ZERO
var _along: float = 0.0        ## metres from the origin along the current heading
var _heading: float = 1.0      ## +1 crawling forward (+Z), -1 crawling back
var _pause_left: float = PAUSE_SECONDS
var _crawl: float = CRAWLS[KEY_2]
var _crawling: bool = false


func _ready() -> void:
	_origin = octopus.position
	mover.set_crawl(0.0)


func _process(delta: float) -> void:
	step(delta)


## Advance the demo by `delta` seconds: idle, crawl along the path, idle, turn round.
func step(delta: float) -> void:
	if not _crawling:
		_pause_left -= delta
		if _pause_left <= 0.0:
			_crawling = true
			mover.set_crawl(_crawl)
		return
	_along += GROUND_SPEED * _crawl * delta
	if _along >= PATH_LENGTH:
		_along = 0.0
		_origin += Vector3(0.0, 0.0, PATH_LENGTH * _heading)
		_heading = -_heading
		octopus.rotation.y = 0.0 if _heading > 0.0 else PI
		_crawling = false
		_pause_left = PAUSE_SECONDS
		mover.set_crawl(0.0)
	octopus.position = _origin + Vector3(0.0, 0.0, _along * _heading)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k: InputEventKey = event as InputEventKey
		if k.pressed and not k.echo:
			handle_key(k.keycode)


## Apply a key. Returns true when the key was one of ours.
func handle_key(keycode: Key) -> bool:
	if not CRAWLS.has(keycode):
		return false
	_crawl = crawl_for_key(keycode)
	if _crawling:
		mover.set_crawl(_crawl)
	return true


## Crawl amount for key 1, 2 or 3; -1 for any other key.
static func crawl_for_key(keycode: Key) -> float:
	return float(CRAWLS[keycode]) if CRAWLS.has(keycode) else -1.0
