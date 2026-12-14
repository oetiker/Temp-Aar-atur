/// Calendar-aware ticks, grid lines and labels for time axes.
///
/// [computeTimeTicks] picks the densest grid whose labels fit, measuring the
/// real label text with a [LabelMeasurer] such as [TextPainterLabelMeasurer].
library;

export 'src/text_painter_measurer.dart';
export 'src/time_step.dart';
export 'src/time_ticks.dart';
