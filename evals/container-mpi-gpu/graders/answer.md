---
type: llm
---

PASS if the job is submitted with -l container, OCS_IMAGE, a parallel environment with 8 slots and 4 per node, and NVIDIA_GPUS=1 per process (the resource counts per slot), starts one process per GPU with mpirun, and the answer says that the user must not set CUDA_VISIBLE_DEVICES because it is set on every node from the GPUs granted there.
FAIL if it requests NVIDIA_GPUS=4 or 8 per slot, or sets CUDA_VISIBLE_DEVICES to fixed numbers.
