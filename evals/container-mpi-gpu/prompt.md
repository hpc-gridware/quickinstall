---
runs: 2
max_turns: 15
allowed_tools: [Read, Glob, Grep, Skill]
---

On our Open Cluster Scheduler cluster the queue container.q runs jobs in Apptainer images, and its GPU hosts have the resource map NVIDIA_GPUS with 4 GPUs each. How does a user run PyTorch training from /shared/images/pytorch.sif on 2 nodes with 4 GPUs each? Other jobs may use GPUs on the same nodes: should the user set CUDA_VISIBLE_DEVICES? Do not run anything.
