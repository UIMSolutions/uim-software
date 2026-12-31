/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.core;

public {
  // The framework umbrella also re-exports uim.service, which defines
  // names owned by this package's compatibility API.
  import std.functional;
  import std.conv;
  import std.datetime;
  import std.exception;
  import uim.core;
  import uim.oop;
  import uim.errors;
  import uim.jsons;
  import uim.ui5;
  import uim.web;

  import uim.software.core.classes;
  import uim.software.core.exceptions;
  // Prefer the local exception base over the one re-exported by uim.oop.
  import uim.software.core.exceptions.exception : UIMException;
  import uim.software.core.helpers;
  import uim.software.core.interfaces;
  import uim.software.core.mixins;
}
