---
type: llm
---

PASS if the admin part sets up a queue with a starter method that runs the job inside the image (container.q), and the user part submits with -l container and a parallel environment, 32 slots, 8 per node (-par 8 or an equivalent fixed allocation rule), OCS_IMAGE set to the image and mpirun started from the image, and the answer keeps tight integration through qrsh.
FAIL if it needs Open MPI on the hosts, or uses ssh between the nodes as the main solution.
