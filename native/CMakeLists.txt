cmake_minimum_required(VERSION 3.10)

project(dodger_bridge LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 14)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Define the shared library target
add_library(dodger_bridge SHARED
    src/dodger_bridge.cpp
    src/dodger_bridge.h
)

# Configuration for output directory structure
set_target_properties(dodger_bridge PROPERTIES
    PUBLIC_HEADER src/dodger_bridge.h
)

# On macOS, enable framework structures if target is bundled
if(APPLE)
    set_target_properties(dodger_bridge PROPERTIES
        FRAMEWORK FALSE
        MACOSX_RPATH TRUE
    )
endif()
