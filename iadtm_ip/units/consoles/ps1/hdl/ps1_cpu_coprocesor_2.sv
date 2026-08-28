



// The Geometry Transformation Engine (GTE) is a co-processor attached to the main processor, specifically designed to do fast maths operations.Since it is the second co-processor of the PS1 it is also called Cop2.

// It is ideal for the mathematics required to do calculations in 3D space, as it is much faster than the main cpu for these sort of calculations.
// Some of the main uses for the GTE are:
// - 3D Rotation/Translation/Projection calculations
// - Fogging calculations
// - Lighting calculations
// - Colour calculations

The ‘CP2’, or Geometry Transformation Engine (GTE), is a specialised math processor that accelerates vector and matrix calculations.

While only operating fixed-point types, it still provides useful operations for 3D graphics, such as:

Matrix or vector multiplication, addition, and vector square.
Perspective transformation (used for 3D projections).
Outer product of two or three vectors (the latter is used for clipping).
Many interpolation functions that use different parameters.
Depth cueing and colour value derived from a light source (used for lighting and colour operations).
Z/depth averaging. I suspect this is used for the ‘ordering table’ (I explain more details in the ‘Graphics’ section).
You don’t need to memorise all of this to follow the rest of the article! Just keep in mind that the GTE takes care of the initial stages of the graphics pipeline, including 3D projection, lighting, and clipping. This will help to generate the required data to send to the GPU for rendering.