# Versions up to 9.1.5: hpc-gridware.com download IDs

Releases up to 9.1.5 have no stable URLs. Each package has a numeric
download ID and a `tmstv` value on the hpc-gridware.com download page.
Only needed if an old release has to be added or corrected; since 9.1.6
use the stable-URL procedure in SKILL.md.

1. Fetch the download page for the version, e.g.
   `https://hpc-gridware.com/download-ocs-X-Y-Z/`, and extract all href
   links containing `/download/` to get the numeric IDs and `tmstv` values.
   Required packages: `bin-lx-amd64`, `bin-lx-arm64`, `bin-ulx-amd64`,
   `common`, `doc`.

2. In `get_download_urls()` of all three `ocs.sh` copies add a `case`
   block for the version (after the last existing one, before `*)`):

   ```sh
   "X.Y.Z")
       case "$arch" in
           "lx-amd64")
               echo "https://hpc-gridware.com/download/NNNNN/?tmstv=XXXXXXXXXX"
               ;;
           "lx-arm64")
               echo "https://hpc-gridware.com/download/NNNNN/?tmstv=XXXXXXXXXX"
               ;;
           "ulx-amd64")
               echo "https://hpc-gridware.com/download/NNNNN/?tmstv=XXXXXXXXXX"
               ;;
           "doc")
               echo "https://hpc-gridware.com/download/NNNNN/?tmstv=XXXXXXXXXX"
               ;;
           "common")
               echo "https://hpc-gridware.com/download/NNNNN/?tmstv=XXXXXXXXXX"
               ;;
           *)
               echo ""
               ;;
       esac
       ;;
   ```

   Also update the error message in the `*)` fallback to list the version.

3. Update the default version near the top of each file if it should become
   the default: `OCS_VERSION="${OCS_VERSION:-X.Y.Z}"`.

4. Add `"X.Y.Z"` to the supported versions pipe list in `main()` and update
   its error message.

The open.clusterscheduler.io site mirrors all older versions too; setting
`OCS_DOWNLOAD_SOURCE=clusterscheduler` makes `get_download_urls()` fetch
any version from there instead of hpc-gridware.com.
