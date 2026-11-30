all: bin/speaker_play

bin/speaker_play: speaker_play.swift | bin
	swiftc -O speaker_play.swift -o bin/speaker_play

bin:
	mkdir -p bin
