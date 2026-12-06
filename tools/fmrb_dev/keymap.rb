# frozen_string_literal: true

# Character -> [USB HID scancode, needs shift] for the two keyboard layouts
# Family mruby knows. The device turns scancode + shift back into a
# character with its own table (fmruby-core main/drivers/usb/fmrb_keymap.c
# in the family-mruby repository); this is that table inverted, so `text`
# types what the device will see. Regenerate it from there if a layout
# changes.
module FmrbDev
  module Keymap
    US = {
      "a" => [4, false], "A" => [4, true], "b" => [5, false], "B" => [5, true],
      "c" => [6, false], "C" => [6, true], "d" => [7, false], "D" => [7, true],
      "e" => [8, false], "E" => [8, true], "f" => [9, false], "F" => [9, true],
      "g" => [10, false], "G" => [10, true], "h" => [11, false], "H" => [11, true],
      "i" => [12, false], "I" => [12, true], "j" => [13, false], "J" => [13, true],
      "k" => [14, false], "K" => [14, true], "l" => [15, false], "L" => [15, true],
      "m" => [16, false], "M" => [16, true], "n" => [17, false], "N" => [17, true],
      "o" => [18, false], "O" => [18, true], "p" => [19, false], "P" => [19, true],
      "q" => [20, false], "Q" => [20, true], "r" => [21, false], "R" => [21, true],
      "s" => [22, false], "S" => [22, true], "t" => [23, false], "T" => [23, true],
      "u" => [24, false], "U" => [24, true], "v" => [25, false], "V" => [25, true],
      "w" => [26, false], "W" => [26, true], "x" => [27, false], "X" => [27, true],
      "y" => [28, false], "Y" => [28, true], "z" => [29, false], "Z" => [29, true],
      "1" => [30, false], "!" => [30, true], "2" => [31, false], "@" => [31, true],
      "3" => [32, false], "#" => [32, true], "4" => [33, false], "$" => [33, true],
      "5" => [34, false], "%" => [34, true], "6" => [35, false], "^" => [35, true],
      "7" => [36, false], "&" => [36, true], "8" => [37, false], "*" => [37, true],
      "9" => [38, false], "(" => [38, true], "0" => [39, false], ")" => [39, true],
      "\n" => [40, false], "\b" => [42, false], "\t" => [43, false], " " => [44, false],
      "-" => [45, false], "_" => [45, true], "=" => [46, false], "+" => [46, true],
      "[" => [47, false], "{" => [47, true], "]" => [48, false], "}" => [48, true],
      "\\" => [49, false], "|" => [49, true], ";" => [51, false], ":" => [51, true],
      "'" => [52, false], "\"" => [52, true], "`" => [53, false], "~" => [53, true],
      "," => [54, false], "<" => [54, true], "." => [55, false], ">" => [55, true],
      "/" => [56, false], "?" => [56, true],
    }.freeze
    JP = {
      "a" => [4, false], "A" => [4, true], "b" => [5, false], "B" => [5, true],
      "c" => [6, false], "C" => [6, true], "d" => [7, false], "D" => [7, true],
      "e" => [8, false], "E" => [8, true], "f" => [9, false], "F" => [9, true],
      "g" => [10, false], "G" => [10, true], "h" => [11, false], "H" => [11, true],
      "i" => [12, false], "I" => [12, true], "j" => [13, false], "J" => [13, true],
      "k" => [14, false], "K" => [14, true], "l" => [15, false], "L" => [15, true],
      "m" => [16, false], "M" => [16, true], "n" => [17, false], "N" => [17, true],
      "o" => [18, false], "O" => [18, true], "p" => [19, false], "P" => [19, true],
      "q" => [20, false], "Q" => [20, true], "r" => [21, false], "R" => [21, true],
      "s" => [22, false], "S" => [22, true], "t" => [23, false], "T" => [23, true],
      "u" => [24, false], "U" => [24, true], "v" => [25, false], "V" => [25, true],
      "w" => [26, false], "W" => [26, true], "x" => [27, false], "X" => [27, true],
      "y" => [28, false], "Y" => [28, true], "z" => [29, false], "Z" => [29, true],
      "1" => [30, false], "!" => [30, true], "2" => [31, false], "\"" => [31, true],
      "3" => [32, false], "#" => [32, true], "4" => [33, false], "$" => [33, true],
      "5" => [34, false], "%" => [34, true], "6" => [35, false], "&" => [35, true],
      "7" => [36, false], "'" => [36, true], "8" => [37, false], "(" => [37, true],
      "9" => [38, false], ")" => [38, true], "0" => [39, false], "\n" => [40, false],
      "\b" => [42, false], "\t" => [43, false], " " => [44, false], "-" => [45, false],
      "=" => [45, true], "^" => [46, false], "~" => [46, true], "@" => [47, false],
      "`" => [47, true], "[" => [48, false], "{" => [48, true], "]" => [50, false],
      "}" => [50, true], ";" => [51, false], "+" => [51, true], ":" => [52, false],
      "*" => [52, true], "," => [54, false], "<" => [54, true], "." => [55, false],
      ">" => [55, true], "/" => [56, false], "?" => [56, true], "\\" => [135, false],
      "_" => [135, true], "|" => [137, true],
    }.freeze

    def self.for(layout) = layout.to_s == "jp" ? JP : US
  end
end
