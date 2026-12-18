# Some embedded systems start with a clock older than the installed dpkg
# database. A future mtime would make every build recreate the Python egg.
# Ninja restat leaves dependents clean when the database content is unchanged.
cmake_minimum_required(VERSION 3.18)
file(SHA256 "${database}" digest)
file(CONFIGURE OUTPUT "${stamp}" CONTENT "@digest@\n" @ONLY)
