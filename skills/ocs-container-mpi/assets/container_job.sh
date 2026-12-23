#!/bin/bash
#$ -N my_mpi_job
#$ -q container.q
#$ -pe openmpi.pe 6
#$ -par 2
#$ -bamount 1
#$ -bunit C
#$ -cwd
#$ -j y
#$ -v OCS_IMAGE=/shared/images/openmpi5.sif

# everything below runs inside the image
mpirun my_program
