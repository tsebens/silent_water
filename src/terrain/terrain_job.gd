class_name TerrainJob
extends RefCounted
## One [TerrainGenerator] run on the [WorkerThreadPool], so generation does not freeze the window. Start it with
## [method start], then call [method poll] each frame from the main thread: it returns true once the run has
## finished, and calls [member on_done] (on the main thread, once) with the output. [method progress] (0..1,
## weighted by the typical stage cost, #1742) and [member stage] (the stage now running) drive a loading display.
## The output equals a synchronous [method TerrainGenerator.generate] with the same inputs. A rejected run
## finishes like any other, with [code]ok == false[/code]. Jobs still running at exit are drained, so no worker
## outlives the process.

## Stages in run order, with their typical cost (relative; from the #1742 timings). Stages not named there are cheap.
const STAGES: Array[StringName] = [&"landforms", &"early_gate", &"erosion", &"shallow", &"features",
		&"landform_classes", &"biomes", &"territory", &"placement", &"late_gate", &"formations", &"rock_cut", &"network"]
const WEIGHTS: Dictionary = {
	&"erosion": 3.1, &"network": 1.9, &"territory": 1.2, &"features": 1.0, &"landform_classes": 0.9,
	&"landforms": 0.7, &"formations": 0.6, &"rock_cut": 1.6, &"biomes": 0.5,
}
const CHEAP_WEIGHT: float = 0.1

## Called once on the main thread, from the [method poll] that sees the run finish, with the [TerrainOutput].
var on_done: Callable = Callable()

static var _live: Array[TerrainJob] = []
static var _drain_hooked: bool = false

var _with_network: bool = true
var _mutex: Mutex = Mutex.new()
var _completed: Array[StringName] = []
var _task_id: int = -1
var _output: TerrainOutput = null
var _finished: bool = false  # set by the worker as its last act
var _done: bool = false  # set by poll, on the main thread
## The stage now running, [code]&"done"[/code] when finished.
var stage: StringName = &"landforms"


## Run [method TerrainGenerator.generate] with these inputs on a worker.
## With [param retry_seeds], a rejected seed is followed by those in turn ([method TerrainGenerator.generate_first_viable]).
static func start(preset: MapPreset, stations: StationList, rules: TerrainRules, seed_value: int,
		network_tuning: NetworkTuning = null, with_network: bool = true, retry_seeds: Array[int] = []) -> TerrainJob:
	var job: TerrainJob = TerrainJob.new()
	job._with_network = with_network
	job._hook_drain()
	_live.append(job)
	job._task_id = WorkerThreadPool.add_task(
			job._run.bind(preset, stations, rules, seed_value, network_tuning, retry_seeds), false, "terrain generation")
	return job


## A job that is already done with [param out] (a cache hit).
static func completed(out: TerrainOutput) -> TerrainJob:
	var job: TerrainJob = TerrainJob.new()
	job._output = out
	job._finished = true
	job._done = true
	job.stage = &"done"
	job._completed.assign(STAGES)
	return job


## Wait for every running job to finish. Called at exit.
static func drain_all() -> void:
	for job: TerrainJob in _live.duplicate():
		job._join()


## Main thread. True once the run has finished (rejected or not); the first such call runs [member on_done].
func poll() -> bool:
	if _done:
		return true
	_mutex.lock()
	var finished: bool = _finished
	_mutex.unlock()
	if not finished:
		return false
	_join()
	_done = true
	stage = &"done"
	if on_done.is_valid():
		on_done.call(_output)
	return true


func is_done() -> bool:
	return _done


## The finished output; null until [method poll] has returned true.
func output() -> TerrainOutput:
	return _output if _done else null


## 0..1, the share of the typical cost already spent; exactly 1.0 when done.
func progress() -> float:
	if _done:
		return 1.0
	_mutex.lock()
	var spent: float = 0.0
	for s: StringName in _completed:
		spent += _weight(s)
	_mutex.unlock()
	return minf(spent / _total_weight(), 0.999)


## Block until finished and return the output (what a caller that cannot wait would use).
func wait() -> TerrainOutput:
	while not poll():
		OS.delay_msec(1)
	return _output


func _weight(s: StringName) -> float:
	return float(WEIGHTS.get(s, CHEAP_WEIGHT))


func _total_weight() -> float:
	var total: float = 0.0
	for s: StringName in STAGES:
		if s != &"network" or _with_network:
			total += _weight(s)
	return total


func _run(preset: MapPreset, stations: StationList, rules: TerrainRules, seed_value: int,
		network_tuning: NetworkTuning, retry_seeds: Array[int]) -> void:
	var seeds: Array[int] = [seed_value]
	seeds.append_array(retry_seeds)
	var out: TerrainOutput = TerrainGenerator.generate_first_viable(preset, stations, rules, seeds, network_tuning,
			_with_network, _on_stage, _on_attempt)
	_mutex.lock()
	_output = out
	_finished = true
	_mutex.unlock()


## Runs on the worker before each retry: the progress starts over.
func _on_attempt(_index: int) -> void:
	_mutex.lock()
	_completed.clear()
	stage = STAGES[0]
	_mutex.unlock()


## Runs on the worker after each stage; [param finished] is the stage that just ended.
func _on_stage(finished: StringName) -> void:
	_mutex.lock()
	if finished != &"done":
		_completed.append(finished)
		var i: int = STAGES.find(finished) + 1
		if i < STAGES.size() and (STAGES[i] != &"network" or _with_network):
			stage = STAGES[i]
	_mutex.unlock()


func _join() -> void:
	if _task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1
	_live.erase(self)


func _hook_drain() -> void:
	if _drain_hooked:
		return
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null:
		tree.root.tree_exiting.connect(TerrainJob.drain_all)
		_drain_hooked = true
