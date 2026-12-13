# ifndef GODOT_HAPI_ENUMS_H
# define GODOT_HAPI_ENUMS_H

#include <godot_cpp/core/binder_common.hpp>
#include "hapi/houdini_api.h"

namespace GodotHAPI
{
namespace Util
{
    enum CurveType {
        CURVE_TYPE_BEZIER = HAPI_CURVETYPE_BEZIER,
        CURVE_TYPE_NURBS = HAPI_CURVETYPE_NURBS,
        CURVE_TYPE_LINEAR = HAPI_CURVETYPE_LINEAR
    };
}
}

VARIANT_ENUM_CAST(GodotHAPI::Util::CurveType)

# endif // GODOT_HAPI_ENUMS_H