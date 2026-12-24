class_name ThreadJoin
## Waiting on the main thread for a thread that may read meshes. Reading one
## (surface_get_arrays) asks the renderer, which answers on the main thread
## only: a plain wait_to_finish there stopped the game for good, for example
## when a player left a run while a barrow was being made (2026-12-24). So the
## renderer's questions are answered while waiting.


## Thread.wait_to_finish.
static func wait(t: Thread) -> Variant:
	while t.is_alive():
		_answer()
	return t.wait_to_finish()


## WorkerThreadPool.wait_for_task_completion.
static func wait_task(id: int) -> void:
	while not WorkerThreadPool.is_task_completed(id):
		_answer()
	WorkerThreadPool.wait_for_task_completion(id)


static func _answer() -> void:
	RenderingServer.force_sync()
	OS.delay_msec(1)
