# Distributed under the OSI-approved BSD 3-Clause License.  See accompanying
# file Copyright.txt or https://cmake.org/licensing for details.

cmake_minimum_required(VERSION 3.5)

file(MAKE_DIRECTORY
  "/home/lincoln/.espressif/v6.0/esp-idf/components/bootloader/subproject"
  "/home/lincoln/FPGA/tangnano1k/TangNano-1K-examples-main/example_led3_addESP_multiplier/esp/build/bootloader"
  "/home/lincoln/FPGA/tangnano1k/TangNano-1K-examples-main/example_led3_addESP_multiplier/esp/build/bootloader-prefix"
  "/home/lincoln/FPGA/tangnano1k/TangNano-1K-examples-main/example_led3_addESP_multiplier/esp/build/bootloader-prefix/tmp"
  "/home/lincoln/FPGA/tangnano1k/TangNano-1K-examples-main/example_led3_addESP_multiplier/esp/build/bootloader-prefix/src/bootloader-stamp"
  "/home/lincoln/FPGA/tangnano1k/TangNano-1K-examples-main/example_led3_addESP_multiplier/esp/build/bootloader-prefix/src"
  "/home/lincoln/FPGA/tangnano1k/TangNano-1K-examples-main/example_led3_addESP_multiplier/esp/build/bootloader-prefix/src/bootloader-stamp"
)

set(configSubDirs )
foreach(subDir IN LISTS configSubDirs)
    file(MAKE_DIRECTORY "/home/lincoln/FPGA/tangnano1k/TangNano-1K-examples-main/example_led3_addESP_multiplier/esp/build/bootloader-prefix/src/bootloader-stamp/${subDir}")
endforeach()
if(cfgdir)
  file(MAKE_DIRECTORY "/home/lincoln/FPGA/tangnano1k/TangNano-1K-examples-main/example_led3_addESP_multiplier/esp/build/bootloader-prefix/src/bootloader-stamp${cfgdir}") # cfgdir has leading slash
endif()
